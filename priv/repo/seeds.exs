# Script for populating the database. You can run it as:
#
#     mix run priv/repo/seeds.exs
#
# Inside the script, you can read and write to any of your
# repositories directly:
#
#     SkillPath.Repo.insert!(%SkillPath.SomeSchema{})
#
# We recommend using the bang functions (`insert!`, `update!`
# and so on) as they will fail if something goes wrong.

count = SkillPath.Catalog.seed!()
IO.puts("Seeded #{count} catalog skills.")

# A made-up sample learner, 12 days into a path, for trying the app.
case SkillPath.Demo.seed!() do
  {:ok, profile} -> IO.puts("Created the sample profile \"#{profile.name}\".")
  {:exists, _profile} -> IO.puts("The sample profile already exists.")
end
