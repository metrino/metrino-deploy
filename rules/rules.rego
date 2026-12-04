package trino

# Who can read which data. Edit this file to change access; the Deploy workflow installs it with
# --set-file accessPolicy.rules=rules/rules.rego. Metrino's access policy (opa/policy.rego in the chart) applies
# these rules and doesn't need changing.
#
# Each key names a catalog, schema, table or column ("catalog.schema.table.column") and lists the Metabase
# groups whose members may read it. Group names must match Metabase's exactly.
#   - The most specific key wins: a table's own key, otherwise its schema's, otherwise its catalog's.
#   - Anything no key covers can only be read by Administrators, who can read everything.
#   - A column someone can't read comes back as NULL. To read a column they also need its table.
#   - Being in any one of the listed groups is enough.
#   - No key can name a schema, table or column with a "." in its name, so only Administrators can read one.
#
# After a change, update rules_test.rego, next to this file, which states what these rules promise, and run
# `just test`.
#
# For example, to let the Analysts group read all of the my_database catalog, but hide the people table's
# email column from everyone except Administrators:
#   rules := {
#   	"my_database": ["Analysts"],
#   	"my_database.public.people.email": [],
#   }
rules := {}
