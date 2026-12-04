defmodule SkillPathWeb.PageController do
  use SkillPathWeb, :controller

  @doc "The app starts at the profile list."
  def home(conn, _params), do: redirect(conn, to: ~p"/profiles")
end
