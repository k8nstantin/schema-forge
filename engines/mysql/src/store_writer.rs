//! Storing an import: inside `Store::write` as the plugin's account, `begin_operation` first, then one statement per
//! destination table, parents before children. An import is at most one statement per destination table plus
//! `begin_operation`'s two, however many objects.
//!
//! The closure builds nothing: it binds vectors built before it, so a retry after a serialization failure runs only the
//! inserts again, each told to the read's store step and counted again as it is sent. Before anything is sent, a table
//! whose columns differ in length is an error naming it (`unnest` pads a shorter array with nulls, so an unevenly built
//! table would be stored wrong without a word); a refusal of the store names the table it was storing, its SQLSTATE
//! kept so a collision is still retried.

use std::sync::Arc;
use std::sync::atomic::{AtomicUsize, Ordering};

use schema_forge_engine::EngineError;
use schema_forge_store::{Account, Store, StoreError, begin_operation};
use uuid::Uuid;

use crate::server_reader::Told;
use crate::store_rows::Rows;

/// A refusal of the store, with the table that was being stored named in its message.
fn naming(table: &str, error: StoreError) -> StoreError {
    match error {
        StoreError::Refused {
            code,
            message,
            constraint,
            detail,
        } => StoreError::Refused {
            code,
            message: format!("storing {table}: {message}"),
            constraint,
            detail,
        },
        other => other,
    }
}

/// Stores the rows as one operation of the open turn. Returns how many statements were sent to the store,
/// `begin_operation`'s two among them.
pub(crate) async fn store_rows(
    store: &Store,
    account: &Account,
    rows: Arc<Rows>,
    design: Uuid,
    turn: Uuid,
    summary: &str,
    told: &Told<'_>,
) -> Result<usize, EngineError> {
    // a table built unevenly is refused here, before a connection is used
    let statements = rows.statements()?;
    // every attempt's statements counted, a retry's again; read once the write is done with the closure
    let sent = Arc::new(AtomicUsize::new(0));
    let counted = Arc::clone(&sent);
    let summary = summary.to_string();
    // each statement told as it is sent, a retry's again: the store's retrying closure holds nothing borrowed, or its
    // future is not Send (rust-lang/rust#100013), so it hands each statement to a channel that never fills, and the step
    // tells them while the write runs; the channel closes when the write is done with the closure
    let (said, mut heard) = tokio::sync::mpsc::unbounded_channel::<String>();
    let write = store.write(account, async move |tx| {
        // begin_operation's two statements, counted as it is called (one it refuses at its first is counted two: the
        // attempt then fails, and is run again or ends the write in an error)
        counted.fetch_add(2, Ordering::Relaxed);
        begin_operation(tx, design, turn, "import", &summary).await?;
        for statement in &statements {
            let _ = said.send(statement.sql.clone());
            counted.fetch_add(1, Ordering::Relaxed);
            let params = (statement.params)(&rows);
            tx.execute(statement.sql.as_str(), &params)
                .await
                .map_err(|e| naming(statement.table, StoreError::from(e)))?;
        }
        Ok(())
    });
    let tell = async {
        while let Some(statement) = heard.recv().await {
            told.sent(&statement);
        }
    };
    let (written, ()) = tokio::join!(write, tell);
    written?;
    Ok(sent.load(Ordering::Relaxed))
}

#[cfg(test)]
pub(crate) mod tests {
    use std::path::Path;

    use schema_forge_core::{Cortex, NewDesign, TurnKind};
    use schema_forge_store::{Accounts, Endpoint};

    use super::*;
    use crate::store_rows::*;

    fn env(name: &str) -> String {
        std::env::var(name).unwrap_or_else(|_| panic!("{name} is not set: run python3 tools/app/app_proofs.py"))
    }

    /// One row of every table an import stores, with the keys between them, and a number of tables besides (the
    /// writer's tests read it too, through `Rows::loaded`).
    #[allow(clippy::too_many_lines)]
    pub(crate) fn rows(design: Uuid, tables: usize) -> Rows {
        let mut r = Rows::default();
        let id = |_: &str| Uuid::now_v7();
        let (server, db) = (id("server"), id("db"));
        // no library: the database refuses one in a design below 9.7, and a compression dictionary outside Percona, which
        // has no 9.7; the library's statement is tried by the 9.7 round trip
        let (t, v, p, trg, ev) = (id("t"), id("v"), id("p"), id("trg"), id("ev"));
        let (ts, srs, acc, role, sv, rg, comp, lf, cd) = (
            id("ts"),
            id("srs"),
            id("acc"),
            id("role"),
            id("sv"),
            id("rg"),
            id("comp"),
            id("lf"),
            id("cd"),
        );
        let (col_t, col_v, idx, part, key, key_col, partitioning) = (
            id("col_t"),
            id("col_v"),
            id("idx"),
            id("part"),
            id("key"),
            id("key_col"),
            t,
        );
        r.namespaces.push(NamespaceRow {
            id: server,
            design,
            parent: None,
            name: "server".into(),
            position: 1.0,
        });
        r.namespaces.push(NamespaceRow {
            id: db,
            design,
            parent: Some(server),
            name: "shop".into(),
            position: 1.0,
        });
        r.mysql_instances.push(MysqlInstanceRow {
            id: server,
            design,
            version: "8.0.46".into(),
            character_set: "utf8mb4".into(),
            collation: "utf8mb4_0900_ai_ci".into(),
            lower_case_table_names: 0,
            sql_mode: String::new(),
        });
        r.mysql_databases.push(MysqlDatabaseRow {
            id: db,
            design,
            character_set: "utf8mb4".into(),
            collation: "utf8mb4_unicode_ci".into(),
            encryption: Some(false),
            read_only: Some(false),
        });
        let object =
            |r: &mut Rows, id: Uuid, namespace: Uuid, kind: &str, name: &str, parent: Option<Uuid>, position: i32| {
                r.objects.push(ObjectRow {
                    id,
                    design,
                    engine: "mysql".into(),
                    namespace,
                    kind: kind.into(),
                    name: name.into(),
                    parent,
                    position: f64::from(position),
                    comment: None,
                });
            };
        object(&mut r, t, db, "table", "t", None, 1);
        object(&mut r, v, db, "view", "v", None, 2);
        object(&mut r, p, db, "procedure", "p", None, 3);
        object(&mut r, trg, db, "trigger", "trg", Some(t), 4);
        object(&mut r, ev, db, "event", "ev", None, 5);
        object(&mut r, ts, server, "tablespace", "ts", None, 1);
        object(&mut r, srs, server, "spatial_reference_system", "srs", None, 2);
        object(&mut r, acc, server, "account", "a@%", None, 3);
        object(&mut r, role, server, "role", "r@%", None, 4);
        object(&mut r, sv, server, "server", "sv", None, 5);
        object(&mut r, rg, server, "resource_group", "rg", None, 6);
        object(&mut r, comp, server, "component", "file://component_x", None, 7);
        object(&mut r, lf, server, "loadable_function", "lf", None, 8);
        object(&mut r, cd, server, "compression_dictionary", "cd", None, 9);
        for (object_id, column_id, name) in [(t, col_t, "id"), (v, col_v, "id")] {
            r.columns.push(ColumnRow {
                id: column_id,
                design,
                object: object_id,
                position: 1,
                name: name.into(),
                r#type: "int".into(),
                nullable: false,
                default_value: None,
                generated_expression: None,
                generated_stored: None,
                collation: None,
                comment: None,
            });
            r.mysql_columns.push(MysqlColumnRow {
                id: column_id,
                design,
                character_set: None,
                default_is_expression: false,
                on_update: None,
                auto_increment: false,
                invisible: false,
                srid: None,
                column_format: None,
                storage: None,
                compression_dictionary: None,
                engine_attribute: None,
                secondary_engine_attribute: None,
                compression_dictionary_name: None,
            });
        }
        r.indexes.push(IndexRow {
            id: idx,
            design,
            object: t,
            position: 1,
            name: "PRIMARY".into(),
            unique: true,
            method: None,
            comment: None,
        });
        r.index_parts.push(IndexPartRow {
            id: part,
            design,
            index: idx,
            position: 1,
            column: Some(col_t),
            expression: None,
            descending: false,
        });
        r.mysql_indexes.push(MysqlIndexRow {
            id: idx,
            design,
            kind: "index".into(),
            parser: None,
            key_block_size: None,
            invisible: false,
            engine_attribute: None,
            secondary_engine_attribute: None,
        });
        r.mysql_index_parts.push(MysqlIndexPartRow {
            id: part,
            design,
            prefix_length: 10,
        });
        r.constraints.push(ConstraintRow {
            id: key,
            design,
            object: t,
            position: 1,
            name: Some("PRIMARY".into()),
            kind: "primary".into(),
            expression: None,
            to_object: None,
            on_delete: None,
            on_update: None,
            enforced: true,
            to_namespace: None,
            to_name: None,
        });
        r.constraint_columns.push(ConstraintColumnRow {
            id: key_col,
            design,
            constraint: key,
            position: 1,
            column: col_t,
            to_column: None,
            to_column_name: None,
        });
        r.dependencies.push(DependencyRow {
            id: id("dep"),
            design,
            object: v,
            uses: Some(t),
            r#as: "reads".into(),
            position: 1,
            uses_namespace: None,
            uses_name: None,
            uses_kind: None,
        });
        r.mysql_partitionings.push(MysqlPartitioningRow {
            id: partitioning,
            design,
            method: "HASH".into(),
            expression: Some("`id`".into()),
            key_algorithm: None,
            partition_count: Some(4),
            sub_method: None,
            sub_expression: None,
            sub_key_algorithm: None,
            subpartition_count: None,
        });
        r.mysql_partitions.push(MysqlPartitionRow {
            id: id("p0"),
            design,
            partitioning,
            parent: None,
            position: 1,
            name: "p0".into(),
            values: None,
            engine: Some("InnoDB".into()),
            comment: None,
            data_directory: None,
            index_directory: None,
            max_rows: Some(10),
            min_rows: None,
            tablespace: None,
        });
        r.mysql_views.push(MysqlViewRow {
            id: v,
            design,
            definition: "select 1 AS `id`".into(),
            algorithm: "UNDEFINED".into(),
            definer: "`root`@`localhost`".into(),
            security: "DEFINER".into(),
            check_option: None,
            character_set_client: "utf8mb4".into(),
            collation_connection: "utf8mb4_0900_ai_ci".into(),
        });
        r.mysql_routines.push(MysqlRoutineRow {
            id: p,
            design,
            parameter_list: "IN x INT".into(),
            returns: None,
            deterministic: false,
            data_access: "CONTAINS SQL".into(),
            security: "DEFINER".into(),
            definer: "`root`@`localhost`".into(),
            language: "SQL".into(),
            body: "SELECT x".into(),
            sql_mode: String::new(),
            character_set_client: "utf8mb4".into(),
            collation_connection: "utf8mb4_0900_ai_ci".into(),
            database_collation: "utf8mb4_unicode_ci".into(),
        });
        r.mysql_routine_parameters.push(MysqlRoutineParameterRow {
            id: id("param"),
            design,
            routine: p,
            position: 1,
            mode: Some("IN".into()),
            name: "x".into(),
            r#type: "int".into(),
        });
        r.mysql_triggers.push(MysqlTriggerRow {
            id: trg,
            design,
            timing: "BEFORE".into(),
            event: "INSERT".into(),
            action_order: 1,
            body: "SET NEW.id = 1".into(),
            definer: "`root`@`localhost`".into(),
            sql_mode: String::new(),
            character_set_client: "utf8mb4".into(),
            collation_connection: "utf8mb4_0900_ai_ci".into(),
            database_collation: "utf8mb4_unicode_ci".into(),
        });
        r.mysql_events.push(MysqlEventRow {
            id: ev,
            design,
            execute_at: Some("2030-06-01 00:00:00".into()),
            interval_value: None,
            interval_field: None,
            starts: None,
            ends: None,
            on_completion: "NOT PRESERVE".into(),
            status: "DISABLE".into(),
            body: "DO 1".into(),
            definer: "`root`@`localhost`".into(),
            time_zone: "+00:00".into(),
            sql_mode: String::new(),
            character_set_client: "utf8mb4".into(),
            collation_connection: "utf8mb4_0900_ai_ci".into(),
            database_collation: "utf8mb4_unicode_ci".into(),
        });
        for (account, user) in [(acc, "a"), (role, "r")] {
            r.mysql_accounts.push(MysqlAccountRow {
                id: account,
                design,
                user_name: user.into(),
                host: "%".into(),
                auth_plugin: Some("caching_sha2_password".into()),
                auth_string: Some("0x24412430303524AB".into()),
                ssl_type: Some("NONE".into()),
                ssl_cipher: None,
                x509_issuer: None,
                x509_subject: None,
                max_queries_per_hour: 0,
                max_updates_per_hour: 0,
                max_connections_per_hour: 0,
                max_user_connections: 0,
                password_expire: Some("DEFAULT".into()),
                password_history: None,
                password_reuse_interval: None,
                password_require_current: Some(String::new()),
                failed_login_attempts: None,
                password_lock_time: None,
                locked: false,
                attributes: Some(r#"{"home": "C:\\ops"}"#.into()),
            });
        }
        r.mysql_role_grants.push(MysqlRoleGrantRow {
            id: id("rg1"),
            design,
            grantee: acc,
            role: Some(role),
            admin_option: false,
            is_default: true,
            role_user: None,
            role_host: None,
        });
        r.mysql_privileges.push(MysqlPrivilegeRow {
            id: id("priv"),
            design,
            grantee: acc,
            privilege: "SELECT".into(),
            level: "global".into(),
            database_name: None,
            object: None,
            object_name: None,
            routine_kind: None,
            column_name: None,
            proxied: None,
            grant_option: false,
            proxied_user: None,
            proxied_host: None,
        });
        r.mysql_servers.push(MysqlServerRow {
            id: sv,
            design,
            wrapper: "mysql".into(),
            host: Some("127.0.0.1".into()),
            port: Some(3306),
            socket: None,
            database_name: Some("shop".into()),
            user_name: Some("app".into()),
            owner: None,
        });
        r.mysql_loadable_functions.push(MysqlLoadableFunctionRow {
            id: lf,
            design,
            returns: "INTEGER".into(),
            aggregate: false,
            library: "x.so".into(),
        });
        r.mysql_components.push(MysqlComponentRow {
            id: comp,
            design,
            urn: "file://component_x".into(),
        });
        r.mysql_resource_groups.push(MysqlResourceGroupRow {
            id: rg,
            design,
            r#type: "USER".into(),
            enabled: true,
            vcpus: None,
            thread_priority: 0,
        });
        r.mysql_spatial_reference_systems.push(MysqlSpatialReferenceSystemRow {
            id: srs,
            design,
            srs_id: 1_000_001,
            definition: "GEOGCS[]".into(),
            organization: None,
            organization_coordsys_id: None,
            description: None,
        });
        r.mysql_tablespaces.push(MysqlTablespaceRow {
            id: ts,
            design,
            engine: "InnoDB".into(),
            file_name: "ts.ibd".into(),
            encryption: None,
            autoextend_size: None,
        });
        r.mysql_compression_dictionaries.push(MysqlCompressionDictionaryRow {
            id: cd,
            design,
            data: "words".into(),
        });
        // table of the one table that has its details above: T's
        r.mysql_tables.push(table_row(t, design));
        // and as many tables as asked, each with its details
        for n in 0..tables {
            let extra = Uuid::now_v7();
            object(
                &mut r,
                extra,
                db,
                "table",
                &format!("extra_{n:05}"),
                None,
                100 + i32::try_from(n).unwrap_or(0),
            );
            r.mysql_tables.push(table_row(extra, design));
        }
        r
    }

    fn table_row(id: Uuid, design: Uuid) -> MysqlTableRow {
        MysqlTableRow {
            id,
            design,
            engine: "InnoDB".into(),
            collation: "utf8mb4_unicode_ci".into(),
            row_format: None,
            auto_increment: Some(1001),
            avg_row_length: None,
            min_rows: None,
            max_rows: None,
            pack_keys: None,
            checksum: None,
            delay_key_write: None,
            key_block_size: None,
            stats_persistent: None,
            stats_auto_recalc: None,
            stats_sample_pages: None,
            compression: None,
            encryption: None,
            tablespace: None,
            storage: None,
            data_directory: None,
            index_directory: None,
            autoextend_size: None,
            engine_attribute: None,
            secondary_engine: None,
            secondary_engine_attribute: None,
            insert_method: None,
            connection: None,
        }
    }

    #[tokio::test]
    #[ignore = "needs a store in a container: python3 tools/app/app_proofs.py runs it"]
    async fn an_import_s_importreport_statements_is_at_most_the_number_of_destination_tables_plus_two_however_many_objects()
     {
        let accounts = Accounts::read(Path::new(&env("SF_TEST_ACCOUNTS"))).expect("the accounts file");
        let endpoint = Endpoint::new(env("SF_TEST_HOST"), env("SF_TEST_PORT").parse().expect("SF_TEST_PORT"));
        let cortex = Cortex::new(Store::new(endpoint, accounts));
        let design = cortex
            .create_design(&NewDesign {
                name: format!("import_{}", Uuid::now_v7().simple()),
                engine: "mysql".into(),
                version: "8.0".into(),
                flavor: "percona".into(),
                comment: None,
            })
            .await
            .expect("a design");
        let turn = cortex
            .open_turn(
                &Account::Service,
                design.id,
                design.main,
                TurnKind::Import,
                "test",
                None,
            )
            .await
            .expect("a turn");
        // one row in each of the tables an import stores, and three hundred tables more
        let rows = rows(design.id.0, 300);
        let destination_tables = rows.statements().expect("statements").len();
        assert_eq!(
            destination_tables, 31,
            "a row in every table of the import but the libraries'"
        );
        let objects = rows.objects.len();
        let sent = store_rows(
            cortex.store(),
            &Account::Plugin("engine_mysql".into()),
            Arc::new(rows),
            design.id.0,
            turn.id.0,
            "imported 8.0.46 from a test",
            &crate::server_reader::Told::start(&schema_forge_engine::NoProgress, crate::server_reader::STORE),
        )
        .await
        .expect("stored");
        // one statement per table and begin_operation's two, however many objects
        assert!(
            sent <= destination_tables + 2,
            "{sent} statements for {destination_tables} tables"
        );
        assert_eq!(objects, 14 + 300);
        let (stored_objects, stored_tables) = cortex
            .store()
            .read(&Account::Reader, async |tx| {
                let id = design.id.0;
                let objects: i64 = tx
                    .query_one("SELECT count(*) FROM cortex.objects WHERE design = $1", &[&id])
                    .await?
                    .get(0);
                let tables: i64 = tx
                    .query_one("SELECT count(*) FROM engine_mysql.tables WHERE design = $1", &[&id])
                    .await?
                    .get(0);
                Ok((objects, tables))
            })
            .await
            .expect("counts");
        assert_eq!(stored_objects, 314);
        assert_eq!(stored_tables, 301);
    }

    #[test]
    fn a_table_built_unevenly_is_an_error_naming_it_and_never_padded_with_nulls() {
        let mut rows = Rows::default();
        // a namespace's id and no name, parent or position
        rows.namespaces.id.push(Uuid::now_v7());
        let refused = rows.statements().expect_err("an uneven table");
        let message = refused.to_string();
        assert!(message.contains("cortex.namespaces"), "{message}");
        assert!(message.contains("design"), "{message}");
        // an even table is stored; no statement is made for a table with no rows
        assert!(Rows::default().statements().expect("no rows").is_empty());
    }
}
