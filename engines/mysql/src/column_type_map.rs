//! MySQL's column types as Arrow's, each with its fidelity: what the Arrow type keeps of the MySQL type. A type the
//! engine does not know is not guessed at: it comes back lost, with the type named.

use std::sync::Arc;

use arrow_schema::{DataType, TimeUnit};
use schema_forge_engine::{Fidelity, Mapped};

fn exact(data_type: DataType) -> Mapped {
    Mapped {
        data_type,
        fidelity: Fidelity::Exact,
    }
}

fn approximate(data_type: DataType, why: &str) -> Mapped {
    Mapped {
        data_type,
        fidelity: Fidelity::Approximate(why.into()),
    }
}

fn lost(data_type: DataType, why: &str) -> Mapped {
    Mapped {
        data_type,
        fidelity: Fidelity::Lost(why.into()),
    }
}

/// The numbers in a type's parentheses: `decimal(12,2)` gives 12 and 2.
fn numbers(text: &str) -> Vec<u32> {
    text.split_once('(')
        .and_then(|(_, rest)| rest.split_once(')'))
        .map(|(inner, _)| inner.split(',').filter_map(|n| n.trim().parse().ok()).collect())
        .unwrap_or_default()
}

/// A MySQL column type, as `COLUMN_TYPE` writes it (`int unsigned`, `varchar(191)`, `enum('a','b')`), as an Arrow type.
pub(crate) fn arrow_type(column_type: &str) -> Mapped {
    let text = column_type.trim().to_ascii_lowercase();
    let base: &str = text.split(['(', ' ']).next().unwrap_or("");
    let unsigned = text.contains(" unsigned");
    let zerofill = text.contains(" zerofill");
    let integer = |signed: DataType, unsigned_type: DataType| {
        let data_type = if unsigned { unsigned_type } else { signed };
        if zerofill {
            approximate(
                data_type,
                "ZEROFILL pads the value for display, which Arrow does not keep",
            )
        } else {
            exact(data_type)
        }
    };
    match base {
        "tinyint" => integer(DataType::Int8, DataType::UInt8),
        "smallint" => integer(DataType::Int16, DataType::UInt16),
        "mediumint" | "int" | "integer" => integer(DataType::Int32, DataType::UInt32),
        "bigint" => integer(DataType::Int64, DataType::UInt64),
        "decimal" | "numeric" | "dec" | "fixed" => {
            let n = numbers(&text);
            let (precision, scale) = (n.first().copied().unwrap_or(10), n.get(1).copied().unwrap_or(0));
            let (Ok(p), Ok(s)) = (u8::try_from(precision), i8::try_from(scale)) else {
                return lost(DataType::Utf8, &format!("a decimal of a size not read: {column_type}"));
            };
            let data_type = if p <= 38 {
                DataType::Decimal128(p, s)
            } else {
                DataType::Decimal256(p, s)
            };
            if unsigned {
                approximate(data_type, "UNSIGNED is not kept: a decimal's sign is part of its value")
            } else {
                exact(data_type)
            }
        }
        "float" => exact(DataType::Float32),
        "double" | "real" => exact(DataType::Float64),
        "char" | "varchar" | "tinytext" | "text" | "mediumtext" | "longtext" => approximate(
            DataType::Utf8,
            "the length, the character set and the collation are not kept",
        ),
        "binary" | "varbinary" | "tinyblob" | "blob" | "mediumblob" | "longblob" => approximate(
            DataType::Binary,
            "the length of a fixed or limited binary type is not kept",
        ),
        "date" => exact(DataType::Date32),
        "datetime" => exact(DataType::Timestamp(TimeUnit::Microsecond, None)),
        "timestamp" => exact(DataType::Timestamp(TimeUnit::Microsecond, Some(Arc::from("UTC")))),
        "time" => approximate(
            DataType::Time64(TimeUnit::Microsecond),
            "MySQL's TIME is a span of time from -838:59:59 to 838:59:59, which a time of day is not",
        ),
        "year" => approximate(DataType::Int16, "a year is held as a number, and 0 stands for 0000"),
        "json" => approximate(DataType::Utf8, "JSON is kept as its text"),
        "enum" | "set" => approximate(DataType::Utf8, "the values the column may hold are not kept"),
        "bit" => approximate(DataType::UInt64, "the width of the bit field is not kept"),
        "geometry" | "point" | "linestring" | "polygon" | "multipoint" | "multilinestring" | "multipolygon"
        | "geometrycollection" | "geomcollection" => {
            lost(DataType::Binary, "the geometry's type and SRID are not kept")
        }
        _ => lost(DataType::Utf8, &format!("a type not known: {column_type}")),
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    /// Every type of a column of the samples, as MySQL 5.7.44 and 8.0.46 wrote it in SHOW CREATE TABLE and
    /// information_schema.COLUMNS.COLUMN_TYPE (tools/mysql/show_server_output.py, 2026-11-28): the integers with and without a display
    /// width, ZEROFILL, decimals, floats, strings, enums and sets, dates and times, JSON, binary, bit and spatial types.
    const SAMPLE_TYPES: &[&str] = &[
        "int unsigned",
        "int(10) unsigned",
        "int(11)",
        "int",
        "bigint",
        "bigint(20)",
        "smallint",
        "int(6) unsigned zerofill",
        "varchar(191)",
        "varchar(8)",
        "char(12)",
        "text",
        "enum('new','active','gone')",
        "set('vip','wholesale','test')",
        "decimal(12,2)",
        "decimal(14,2)",
        "float(7,3)",
        "timestamp",
        "datetime",
        "datetime(3)",
        "date",
        "point",
        "json",
        "binary(16)",
        "binary(2)",
    ];

    #[test]
    fn every_mysql_type_of_the_samples_maps_to_an_arrow_type_with_its_fidelity() {
        for text in SAMPLE_TYPES {
            let mapped = arrow_type(text);
            assert!(
                !matches!(&mapped.fidelity, Fidelity::Lost(why) if why.starts_with("a type not known")),
                "{text} is not mapped: {mapped:?}"
            );
        }
        // the integers are exact, unsigned to Arrow's unsigned
        assert_eq!(arrow_type("int unsigned"), exact(DataType::UInt32));
        assert_eq!(arrow_type("int(11)"), exact(DataType::Int32));
        assert_eq!(arrow_type("bigint"), exact(DataType::Int64));
        assert_eq!(arrow_type("smallint"), exact(DataType::Int16));
        // a decimal keeps its precision and scale; above 38 digits it is Decimal256
        assert_eq!(arrow_type("decimal(12,2)"), exact(DataType::Decimal128(12, 2)));
        assert_eq!(arrow_type("decimal(65,30)"), exact(DataType::Decimal256(65, 30)));
        assert_eq!(arrow_type("float(7,3)"), exact(DataType::Float32));
        // strings, JSON, enums and sets are text, approximately; the binary types are bytes, approximately
        assert!(matches!(
            arrow_type("varchar(191)"),
            Mapped {
                data_type: DataType::Utf8,
                fidelity: Fidelity::Approximate(_)
            }
        ));
        assert!(matches!(
            arrow_type("json"),
            Mapped {
                data_type: DataType::Utf8,
                fidelity: Fidelity::Approximate(_)
            }
        ));
        assert!(matches!(
            arrow_type("enum('a','b')"),
            Mapped {
                data_type: DataType::Utf8,
                fidelity: Fidelity::Approximate(_)
            }
        ));
        assert!(matches!(
            arrow_type("binary(16)"),
            Mapped {
                data_type: DataType::Binary,
                fidelity: Fidelity::Approximate(_)
            }
        ));
        // dates and times: a TIMESTAMP is in UTC
        assert_eq!(arrow_type("date"), exact(DataType::Date32));
        assert_eq!(
            arrow_type("datetime(3)"),
            exact(DataType::Timestamp(TimeUnit::Microsecond, None))
        );
        assert_eq!(
            arrow_type("timestamp"),
            exact(DataType::Timestamp(TimeUnit::Microsecond, Some(Arc::from("UTC"))))
        );
        // ZEROFILL is display only, and a spatial type loses its geometry type and SRID
        assert!(matches!(
            arrow_type("int(6) unsigned zerofill"),
            Mapped {
                data_type: DataType::UInt32,
                fidelity: Fidelity::Approximate(_)
            }
        ));
        assert!(matches!(
            arrow_type("point"),
            Mapped {
                data_type: DataType::Binary,
                fidelity: Fidelity::Lost(_)
            }
        ));
        assert!(matches!(
            arrow_type("bit(1)"),
            Mapped {
                data_type: DataType::UInt64,
                fidelity: Fidelity::Approximate(_)
            }
        ));
        // a type nobody mapped is lost, named
        assert!(matches!(arrow_type("hstore"), Mapped { fidelity: Fidelity::Lost(why), .. } if why.contains("hstore")));
    }
}
