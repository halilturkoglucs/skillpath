defmodule SkillPath.Repo do
  use Ecto.Repo,
    otp_app: :skill_path,
    adapter: Ecto.Adapters.SQLite3
end
