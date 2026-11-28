//! engine_mysql: a live MySQL server read into the plugin's tables, and a design written back as SQL.
// scaffolding of the build's steps, removed when step 11 ties the modules together: a lint expectation that is not
// fulfilled is itself a warning, so it cannot outlive the dead code it covers
#![expect(dead_code, reason = "the modules are built step by step; step 11 uses them all")]

mod build;
mod catalog;
mod load;
mod quote;
mod read;
mod rows;
mod show;
mod sql;
mod store;
mod types;
