defmodule SkillPathWeb.PageControllerTest do
  use SkillPathWeb.ConnCase

  test "GET / redirects to the profile list", %{conn: conn} do
    conn = get(conn, ~p"/")
    assert redirected_to(conn) == ~p"/profiles"
  end
end
