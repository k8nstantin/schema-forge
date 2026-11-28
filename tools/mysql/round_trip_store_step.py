"""The store step of tools/mysql/prototype_round_trip.py: a model stored in a fresh store (the cortex installed, engine_mysql plugged
in) the real way, the app opening a turn and engine_mysql_service writing under it, then read back as
engine_mysql_service (the plugin reads its own rows to write a design back)."""
import json
import os
import re
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.dirname(HERE))
sys.path.insert(0, os.path.join(os.path.dirname(os.path.dirname(HERE)), "engines", "mysql"))
import prototype_rows  # noqa: E402
from sf.cortex_test_fixture import as_role, new_design, plugin_turn  # noqa: E402
from sf.plugin_installer import plug_folder  # noqa: E402
from sf.owner_install_sql import cortex_sql, script  # noqa: E402
from sf.store_container import Store  # noqa: E402


def only_what_it_wrote(back, model):
    """The model read back, without the columns the prototype never writes that the store holds as NULL: the schema
    grows (engine_mysql.accounts.auth_string, which the Rust engine fills), the prototype does not, and reads every
    column. A column the prototype wrote, or one holding a value, is still compared."""
    for key, obj in back.get("objects", {}).items():
        written = model.get("objects", {}).get(key, {}).get("details", {})
        details = obj.get("details")
        if isinstance(details, dict):
            for column in [c for c, v in details.items() if v is None and c not in written]:
                del details[column]
    return back


def round_trip_store(model, image, flavor=None):
    """(the model read back from the store, the number of rows written); a design of the flavor named, or the image's."""
    version = re.search(r":(\d+\.\d+)", image).group(1)
    flavor = flavor or ("percona" if "percona" in image else "mysql")
    with Store("sf-mysql-store") as store:
        store.sql(script(cortex_sql()))
        plug_folder(store, "engines/mysql")
        design, branch = new_design(store, f"roundtrip_{flavor}_{version}".replace(".", "_"), "mysql", version, flavor)
        sql, n = prototype_rows.insert_sql(model, design)
        plugin_turn(store, design, branch, sql, "engine_mysql_service")
        back = json.loads(store.sql(as_role("engine_mysql_service", prototype_rows.select_sql(design) + ";"))[1].strip())
    return only_what_it_wrote(prototype_rows.model_from(back), model), n
