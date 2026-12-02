//! The rows an import stores: for each destination table, one struct of vectors, one vector per column, in the table's
//! column order, and the one statement that stores it: `INSERT INTO t (c1, ..., cn) SELECT u.c1, ..., u.cn FROM
//! unnest($1::type1[], ..., $n::typen[]) AS u(c1, ..., cn)`.
//!
//! Every table is declared once, below, from its file under `schema/cortex` or `engines/mysql/schema`: its columns, each
//! with the Rust type it holds and the PostgreSQL type its vector is bound as. A column the import never fills (the
//! mapping's `unfilled`) is not here and takes its default. A column bound as another type than its own is cast in the
//! select list: a `NUMERIC` position bound as `int4[]`, a `JSONB` column bound as `text[]`; no value crosses as JSON.
//! The order of the tables below is the order they are stored in: parents before children.

use schema_forge_engine::EngineError;
use schema_forge_store::{Row, ToSql, Transaction};
use uuid::Uuid;

/// One statement of an import: a table's rows, stored whole.
pub(crate) struct Statement {
    /// The table, as `schema.table`.
    pub table: &'static str,
    /// The `INSERT` statement.
    pub sql: String,
    /// The table's vectors as the statement's parameters.
    pub params: for<'r> fn(&'r Rows) -> Vec<&'r (dyn ToSql + Sync)>,
    /// How many rows it stores.
    pub rows: usize,
}

impl std::fmt::Debug for Statement {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        f.debug_struct("Statement")
            .field("table", &self.table)
            .field("rows", &self.rows)
            .finish_non_exhaustive()
    }
}

macro_rules! tables {
    ($(
        $field:ident: $table:ident / $row:ident = $name:literal {
            $( $col:ident : $ty:ty = $bind:literal $( => $cast:literal )? $( <= $read:literal )? ),+ $(,)?
        }
    )+) => {
        $(
            #[doc = concat!("One row of `", $name, "`.")]
            #[derive(Clone, Debug)]
            pub(crate) struct $row {
                $( pub $col: $ty, )+
            }

            impl $row {
                /// The statement that reads a design's rows of the table, one query per table; a column stored as another
                /// type than the one it is held as is cast in the select list.
                fn select() -> String {
                    let columns: Vec<String> = vec![ $( {
                        let column = stringify!($col).trim_start_matches("r#");
                        let read: Option<&str> = None $( .or(Some($read)) )?;
                        match read {
                            Some(read) => format!("\"{column}\"::{read} AS \"{column}\""),
                            None => format!("\"{column}\""),
                        }
                    } ),+ ];
                    format!("SELECT {} FROM {} WHERE design = $1 ORDER BY id", columns.join(", "), $name)
                }

                /// A row as the store gives it.
                fn from_pg(row: &Row) -> $row {
                    $row { $( $col: row.get(stringify!($col).trim_start_matches("r#")) ),+ }
                }
            }

            #[doc = concat!("The rows of `", $name, "`, one vector per column.")]
            #[derive(Debug, Default)]
            pub(crate) struct $table {
                $( pub $col: Vec<$ty>, )+
            }

            impl $table {
                /// Adds a row: one value to every column.
                pub(crate) fn push(&mut self, row: $row) {
                    $( self.$col.push(row.$col); )+
                }

                /// The rows again, one struct each, as the store gives them back (a test's fixture, read by the writer).
                #[cfg(test)]
                pub(crate) fn rows(&self) -> Vec<$row> {
                    (0..self.len()).map(|i| $row { $( $col: self.$col[i].clone() ),+ }).collect()
                }

                fn lengths(&self) -> Vec<(&'static str, usize)> {
                    vec![ $( (stringify!($col), self.$col.len()) ),+ ]
                }

                /// How many rows.
                pub(crate) fn len(&self) -> usize {
                    self.lengths().first().map_or(0, |&(_, n)| n)
                }

                /// Every column holds as many values as the first: `unnest` pads a shorter array with nulls, so a table
                /// built unevenly would be stored wrong without a word.
                fn check(&self) -> Result<(), EngineError> {
                    let lengths = self.lengths();
                    let (first, n) = lengths[0];
                    for &(column, len) in &lengths {
                        if len != n {
                            return Err(EngineError::Source(format!(
                                "{}: the column {column} holds {len} values and the column {first} holds {n}: the rows are not stored",
                                $name
                            )));
                        }
                    }
                    Ok(())
                }

                fn params(&self) -> Vec<&(dyn ToSql + Sync)> {
                    vec![ $( &self.$col as &(dyn ToSql + Sync) ),+ ]
                }

                fn sql() -> String {
                    let columns: Vec<String> = vec![ $( format!("\"{}\"", stringify!($col).trim_start_matches("r#")) ),+ ];
                    let casts: Vec<Option<&str>> = vec![ $( None $( .or(Some($cast)) )? ),+ ];
                    let binds: Vec<&str> = vec![ $( $bind ),+ ];
                    let selected: Vec<String> = columns
                        .iter()
                        .zip(&casts)
                        .map(|(c, cast)| match cast {
                            Some(cast) => format!("u.{c}::{cast}"),
                            None => format!("u.{c}"),
                        })
                        .collect();
                    let unnested: Vec<String> = binds
                        .iter()
                        .enumerate()
                        .map(|(i, bind)| format!("${}::{bind}[]", i + 1))
                        .collect();
                    format!(
                        "INSERT INTO {} ({}) SELECT {} FROM unnest({}) AS u({})",
                        $name,
                        columns.join(", "),
                        selected.join(", "),
                        unnested.join(", "),
                        columns.join(", ")
                    )
                }
            }
        )+

        /// Every table of an import, in the order they are stored.
        #[derive(Debug, Default)]
        pub(crate) struct Rows {
            $( pub $field: $table, )+
        }

        impl Rows {
            /// The statements that store the rows, one per table that has any, in order. A table built unevenly is an
            /// error naming it, before anything is sent.
            pub(crate) fn statements(&self) -> Result<Vec<Statement>, EngineError> {
                let mut statements = Vec::new();
                $(
                    self.$field.check()?;
                    if self.$field.len() > 0 {
                        fn params(rows: &Rows) -> Vec<&(dyn ToSql + Sync)> {
                            rows.$field.params()
                        }
                        statements.push(Statement {
                            table: $name,
                            sql: $table::sql(),
                            params,
                            rows: self.$field.len(),
                        });
                    }
                )+
                Ok(statements)
            }

            /// How many rows in all.
            pub(crate) fn count(&self) -> usize {
                0 $( + self.$field.len() )+
            }

            /// The rows as the store gives them back: what the writer reads (a test's fixture).
            #[cfg(test)]
            pub(crate) fn loaded(&self) -> Loaded {
                Loaded { $( $field: self.$field.rows(), )+ }
            }
        }

        /// Every row of a design in every table, as the store gives them, one vector of rows per table.
        #[derive(Debug, Default)]
        pub(crate) struct Loaded {
            $( pub $field: Vec<$row>, )+
        }

        impl Loaded {
            /// One query per table: the design's rows, in a transaction of their own.
            pub(crate) async fn read(
                tx: &Transaction<'_>,
                design: Uuid,
            ) -> Result<Loaded, schema_forge_store::StoreError> {
                let mut loaded = Loaded::default();
                $(
                    loaded.$field = tx
                        .query(&$row::select(), &[&design])
                        .await?
                        .iter()
                        .map($row::from_pg)
                        .collect();
                )+
                Ok(loaded)
            }
        }
    };
}

tables! {
    // --- the cortex's model, which every engine shares --------------------------------------------------------------
    namespaces: Namespaces / NamespaceRow = "cortex.namespaces" {
        id: Uuid = "uuid",
        design: Uuid = "uuid",
        parent: Option<Uuid> = "uuid",
        name: String = "text",
        position: f64 = "float8" => "numeric" <= "float8",
    }
    objects: Objects / ObjectRow = "cortex.objects" {
        id: Uuid = "uuid",
        design: Uuid = "uuid",
        engine: String = "text",
        namespace: Uuid = "uuid",
        kind: String = "text",
        name: String = "text",
        parent: Option<Uuid> = "uuid",
        position: f64 = "float8" => "numeric" <= "float8",
        comment: Option<String> = "text",
    }
    columns: Columns / ColumnRow = "cortex.columns" {
        id: Uuid = "uuid",
        design: Uuid = "uuid",
        object: Uuid = "uuid",
        position: i32 = "int4",
        name: String = "text",
        r#type: String = "text",
        nullable: bool = "bool",
        default_value: Option<String> = "text",
        generated_expression: Option<String> = "text",
        generated_stored: Option<bool> = "bool",
        collation: Option<String> = "text",
        comment: Option<String> = "text",
    }
    indexes: Indexes / IndexRow = "cortex.indexes" {
        id: Uuid = "uuid",
        design: Uuid = "uuid",
        object: Uuid = "uuid",
        position: i32 = "int4",
        name: String = "text",
        unique: bool = "bool",
        method: Option<String> = "text",
        comment: Option<String> = "text",
    }
    index_parts: IndexParts / IndexPartRow = "cortex.index_parts" {
        id: Uuid = "uuid",
        design: Uuid = "uuid",
        index: Uuid = "uuid",
        position: i32 = "int4",
        column: Option<Uuid> = "uuid",
        expression: Option<String> = "text",
        descending: bool = "bool",
    }
    constraints: Constraints / ConstraintRow = "cortex.constraints" {
        id: Uuid = "uuid",
        design: Uuid = "uuid",
        object: Uuid = "uuid",
        position: i32 = "int4",
        name: Option<String> = "text",
        kind: String = "text",
        expression: Option<String> = "text",
        to_object: Option<Uuid> = "uuid",
        on_delete: Option<String> = "text",
        on_update: Option<String> = "text",
        enforced: bool = "bool",
        // a foreign key to a table the design does not hold, by its name (the cortex's version 6)
        to_namespace: Option<String> = "text",
        to_name: Option<String> = "text",
    }
    constraint_columns: ConstraintColumns / ConstraintColumnRow = "cortex.constraint_columns" {
        id: Uuid = "uuid",
        design: Uuid = "uuid",
        constraint: Uuid = "uuid",
        position: i32 = "int4",
        column: Uuid = "uuid",
        to_column: Option<Uuid> = "uuid",
        to_column_name: Option<String> = "text",
    }
    dependencies: Dependencies / DependencyRow = "cortex.dependencies" {
        id: Uuid = "uuid",
        design: Uuid = "uuid",
        object: Uuid = "uuid",
        // the object used, or, when the design does not hold it, its namespace, name and kind
        uses: Option<Uuid> = "uuid",
        r#as: String = "text",
        position: i32 = "int4",
        uses_namespace: Option<String> = "text",
        uses_name: Option<String> = "text",
        uses_kind: Option<String> = "text",
    }

    // --- engine_mysql's own tables ------------------------------------------------------------------------------------
    mysql_instances: MysqlInstances / MysqlInstanceRow = "engine_mysql.instances" {
        id: Uuid = "uuid",
        design: Uuid = "uuid",
        version: String = "text",
        character_set: String = "text",
        collation: String = "text",
        lower_case_table_names: i32 = "int4",
        sql_mode: String = "text",
    }
    mysql_databases: MysqlDatabases / MysqlDatabaseRow = "engine_mysql.databases" {
        id: Uuid = "uuid",
        design: Uuid = "uuid",
        character_set: String = "text",
        collation: String = "text",
        encryption: Option<bool> = "bool",
        read_only: Option<bool> = "bool",
    }
    mysql_tables: MysqlTables / MysqlTableRow = "engine_mysql.tables" {
        id: Uuid = "uuid",
        design: Uuid = "uuid",
        engine: String = "text",
        collation: String = "text",
        row_format: Option<String> = "text",
        auto_increment: Option<i64> = "int8",
        avg_row_length: Option<i64> = "int8",
        min_rows: Option<i64> = "int8",
        max_rows: Option<i64> = "int8",
        pack_keys: Option<String> = "text",
        checksum: Option<bool> = "bool",
        delay_key_write: Option<bool> = "bool",
        key_block_size: Option<i32> = "int4",
        stats_persistent: Option<String> = "text",
        stats_auto_recalc: Option<String> = "text",
        stats_sample_pages: Option<String> = "text",
        compression: Option<String> = "text",
        encryption: Option<bool> = "bool",
        tablespace: Option<String> = "text",
        storage: Option<String> = "text",
        data_directory: Option<String> = "text",
        index_directory: Option<String> = "text",
        autoextend_size: Option<String> = "text",
        engine_attribute: Option<String> = "text",
        secondary_engine: Option<String> = "text",
        secondary_engine_attribute: Option<String> = "text",
        insert_method: Option<String> = "text",
        connection: Option<String> = "text",
    }
    mysql_columns: MysqlColumns / MysqlColumnRow = "engine_mysql.columns" {
        id: Uuid = "uuid",
        design: Uuid = "uuid",
        character_set: Option<String> = "text",
        default_is_expression: bool = "bool",
        on_update: Option<String> = "text",
        auto_increment: bool = "bool",
        invisible: bool = "bool",
        srid: Option<i32> = "int4",
        column_format: Option<String> = "text",
        storage: Option<String> = "text",
        compression_dictionary: Option<Uuid> = "uuid",
        engine_attribute: Option<String> = "text",
        secondary_engine_attribute: Option<String> = "text",
        // Percona: a dictionary the design does not hold, by its name (engine_mysql's version 2)
        compression_dictionary_name: Option<String> = "text",
    }
    mysql_indexes: MysqlIndexes / MysqlIndexRow = "engine_mysql.indexes" {
        id: Uuid = "uuid",
        design: Uuid = "uuid",
        kind: String = "text",
        parser: Option<String> = "text",
        key_block_size: Option<i32> = "int4",
        invisible: bool = "bool",
        engine_attribute: Option<String> = "text",
        secondary_engine_attribute: Option<String> = "text",
    }
    mysql_index_parts: MysqlIndexParts / MysqlIndexPartRow = "engine_mysql.index_parts" {
        id: Uuid = "uuid",
        design: Uuid = "uuid",
        prefix_length: i32 = "int4",
    }
    mysql_partitionings: MysqlPartitionings / MysqlPartitioningRow = "engine_mysql.partitionings" {
        id: Uuid = "uuid",
        design: Uuid = "uuid",
        method: String = "text",
        expression: Option<String> = "text",
        key_algorithm: Option<i32> = "int4",
        partition_count: Option<i32> = "int4",
        sub_method: Option<String> = "text",
        sub_expression: Option<String> = "text",
        sub_key_algorithm: Option<i32> = "int4",
        subpartition_count: Option<i32> = "int4",
    }
    mysql_partitions: MysqlPartitions / MysqlPartitionRow = "engine_mysql.partitions" {
        id: Uuid = "uuid",
        design: Uuid = "uuid",
        partitioning: Uuid = "uuid",
        parent: Option<Uuid> = "uuid",
        position: i32 = "int4",
        name: String = "text",
        values: Option<String> = "text",
        engine: Option<String> = "text",
        comment: Option<String> = "text",
        data_directory: Option<String> = "text",
        index_directory: Option<String> = "text",
        max_rows: Option<i64> = "int8",
        min_rows: Option<i64> = "int8",
        tablespace: Option<String> = "text",
    }
    mysql_views: MysqlViews / MysqlViewRow = "engine_mysql.views" {
        id: Uuid = "uuid",
        design: Uuid = "uuid",
        definition: String = "text",
        algorithm: String = "text",
        definer: String = "text",
        security: String = "text",
        check_option: Option<String> = "text",
        character_set_client: String = "text",
        collation_connection: String = "text",
    }
    mysql_routines: MysqlRoutines / MysqlRoutineRow = "engine_mysql.routines" {
        id: Uuid = "uuid",
        design: Uuid = "uuid",
        parameter_list: String = "text",
        returns: Option<String> = "text",
        deterministic: bool = "bool",
        data_access: String = "text",
        security: String = "text",
        definer: String = "text",
        language: String = "text",
        body: String = "text",
        sql_mode: String = "text",
        character_set_client: String = "text",
        collation_connection: String = "text",
        database_collation: String = "text",
    }
    mysql_routine_parameters: MysqlRoutineParameters / MysqlRoutineParameterRow = "engine_mysql.routine_parameters" {
        id: Uuid = "uuid",
        design: Uuid = "uuid",
        routine: Uuid = "uuid",
        position: i32 = "int4",
        mode: Option<String> = "text",
        name: String = "text",
        r#type: String = "text",
    }
    mysql_triggers: MysqlTriggers / MysqlTriggerRow = "engine_mysql.triggers" {
        id: Uuid = "uuid",
        design: Uuid = "uuid",
        timing: String = "text",
        event: String = "text",
        action_order: i32 = "int4",
        body: String = "text",
        definer: String = "text",
        sql_mode: String = "text",
        character_set_client: String = "text",
        collation_connection: String = "text",
        database_collation: String = "text",
    }
    mysql_events: MysqlEvents / MysqlEventRow = "engine_mysql.events" {
        id: Uuid = "uuid",
        design: Uuid = "uuid",
        execute_at: Option<String> = "text",
        interval_value: Option<String> = "text",
        interval_field: Option<String> = "text",
        starts: Option<String> = "text",
        ends: Option<String> = "text",
        on_completion: String = "text",
        status: String = "text",
        body: String = "text",
        definer: String = "text",
        time_zone: String = "text",
        sql_mode: String = "text",
        character_set_client: String = "text",
        collation_connection: String = "text",
        database_collation: String = "text",
    }
    mysql_libraries: MysqlLibraries / MysqlLibraryRow = "engine_mysql.libraries" {
        id: Uuid = "uuid",
        design: Uuid = "uuid",
        language: String = "text",
        source: String = "text",
        sql_mode: String = "text",
    }
    mysql_accounts: MysqlAccounts / MysqlAccountRow = "engine_mysql.accounts" {
        id: Uuid = "uuid",
        design: Uuid = "uuid",
        user_name: String = "text",
        host: String = "text",
        auth_plugin: Option<String> = "text",
        auth_string: Option<String> = "text",
        ssl_type: Option<String> = "text",
        ssl_cipher: Option<String> = "text",
        x509_issuer: Option<String> = "text",
        x509_subject: Option<String> = "text",
        max_queries_per_hour: i32 = "int4",
        max_updates_per_hour: i32 = "int4",
        max_connections_per_hour: i32 = "int4",
        max_user_connections: i32 = "int4",
        password_expire: Option<String> = "text",
        password_history: Option<String> = "text",
        password_reuse_interval: Option<String> = "text",
        password_require_current: Option<String> = "text",
        failed_login_attempts: Option<i32> = "int4",
        password_lock_time: Option<String> = "text",
        locked: bool = "bool",
        attributes: Option<String> = "text" => "jsonb" <= "text",
    }
    mysql_role_grants: MysqlRoleGrants / MysqlRoleGrantRow = "engine_mysql.role_grants" {
        id: Uuid = "uuid",
        design: Uuid = "uuid",
        grantee: Uuid = "uuid",
        // the role granted, or, when the design does not hold it, its user and host (engine_mysql's version 2)
        role: Option<Uuid> = "uuid",
        admin_option: bool = "bool",
        is_default: bool = "bool",
        role_user: Option<String> = "text",
        role_host: Option<String> = "text",
    }
    mysql_privileges: MysqlPrivileges / MysqlPrivilegeRow = "engine_mysql.privileges" {
        id: Uuid = "uuid",
        design: Uuid = "uuid",
        grantee: Uuid = "uuid",
        privilege: String = "text",
        level: String = "text",
        database_name: Option<String> = "text",
        object: Option<Uuid> = "uuid",
        object_name: Option<String> = "text",
        routine_kind: Option<String> = "text",
        column_name: Option<String> = "text",
        proxied: Option<Uuid> = "uuid",
        grant_option: bool = "bool",
        // the account a PROXY grant names when the design does not hold it (engine_mysql's version 2)
        proxied_user: Option<String> = "text",
        proxied_host: Option<String> = "text",
    }
    mysql_servers: MysqlServers / MysqlServerRow = "engine_mysql.servers" {
        id: Uuid = "uuid",
        design: Uuid = "uuid",
        wrapper: String = "text",
        host: Option<String> = "text",
        port: Option<i32> = "int4",
        socket: Option<String> = "text",
        database_name: Option<String> = "text",
        user_name: Option<String> = "text",
        owner: Option<String> = "text",
    }
    mysql_loadable_functions: MysqlLoadableFunctions / MysqlLoadableFunctionRow = "engine_mysql.loadable_functions" {
        id: Uuid = "uuid",
        design: Uuid = "uuid",
        returns: String = "text",
        aggregate: bool = "bool",
        library: String = "text",
    }
    mysql_components: MysqlComponents / MysqlComponentRow = "engine_mysql.components" {
        id: Uuid = "uuid",
        design: Uuid = "uuid",
        urn: String = "text",
    }
    mysql_resource_groups: MysqlResourceGroups / MysqlResourceGroupRow = "engine_mysql.resource_groups" {
        id: Uuid = "uuid",
        design: Uuid = "uuid",
        r#type: String = "text",
        enabled: bool = "bool",
        vcpus: Option<String> = "text",
        thread_priority: i32 = "int4",
    }
    mysql_spatial_reference_systems: MysqlSpatialReferenceSystems / MysqlSpatialReferenceSystemRow = "engine_mysql.spatial_reference_systems" {
        id: Uuid = "uuid",
        design: Uuid = "uuid",
        srs_id: i64 = "int8",
        definition: String = "text",
        organization: Option<String> = "text",
        organization_coordsys_id: Option<i64> = "int8",
        description: Option<String> = "text",
    }
    mysql_tablespaces: MysqlTablespaces / MysqlTablespaceRow = "engine_mysql.tablespaces" {
        id: Uuid = "uuid",
        design: Uuid = "uuid",
        engine: String = "text",
        file_name: String = "text",
        encryption: Option<bool> = "bool",
        autoextend_size: Option<String> = "text",
    }
    mysql_compression_dictionaries: MysqlCompressionDictionaries / MysqlCompressionDictionaryRow = "engine_mysql.compression_dictionaries" {
        id: Uuid = "uuid",
        design: Uuid = "uuid",
        data: String = "text",
    }
}
