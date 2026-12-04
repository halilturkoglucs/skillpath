defmodule SkillPathWeb.PageController do
  use SkillPathWeb, :controller

  def home(conn, _params) do
    render(conn, :home)
  end
end
