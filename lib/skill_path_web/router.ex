defmodule SkillPathWeb.Router do
  use SkillPathWeb, :router

  pipeline :browser do
    plug :accepts, ["html"]
    plug :fetch_session
    plug :fetch_live_flash
    plug :put_root_layout, html: {SkillPathWeb.Layouts, :root}
    plug :protect_from_forgery
    plug :put_csp_nonce
    plug :put_secure_browser_headers, %{"content-security-policy" => "default-src 'self'"}
    plug :put_content_security_policy
  end

  pipeline :api do
    plug :accepts, ["json"]
  end

  scope "/", SkillPathWeb do
    pipe_through :browser

    get "/", PageController, :home

    live_session :default, on_mount: [SkillPathWeb.LiveSandbox, SkillPathWeb.LocalTime] do
      live "/profiles", ProfileLive.Index, :index
      live "/profiles/:id", ProfileLive.Show, :show
      live "/profiles/:id/welcome", ProfileLive.Welcome, :welcome
      live "/profiles/:id/sources", ProfileLive.Sources, :sources
      live "/ai", AILive, :index
    end
  end

  # Other scopes may use custom stacks.
  # scope "/api", SkillPathWeb do
  #   pipe_through :api
  # end

  # Enable LiveDashboard and Swoosh mailbox preview in development
  if Application.compile_env(:skill_path, :dev_routes) do
    # If you want to use the LiveDashboard in production, you should put
    # it behind authentication and allow only admins to access it.
    # If your application does not have an admins-only section yet,
    # you can use Plug.BasicAuth to set up some basic authentication
    # as long as you are also using SSL (which you should anyway).
    import Phoenix.LiveDashboard.Router

    scope "/dev" do
      pipe_through :browser

      live_dashboard "/dashboard",
        metrics: SkillPathWeb.Telemetry,
        csp_nonce_assign_key: :csp_nonce

      forward "/mailbox", Plug.Swoosh.MailboxPreview
    end
  end

  # A per-request nonce lets the root layout's inline theme script run
  # under a strict CSP without allowing 'unsafe-inline' scripts.
  defp put_csp_nonce(conn, _opts) do
    nonce = 18 |> :crypto.strong_rand_bytes() |> Base.encode64()
    assign(conn, :csp_nonce, nonce)
  end

  defp put_content_security_policy(conn, _opts) do
    nonce = conn.assigns.csp_nonce

    policy =
      Enum.join(
        [
          "default-src 'self'",
          "script-src 'self' 'nonce-#{nonce}'",
          "style-src 'self' 'unsafe-inline'",
          "img-src 'self' data:",
          "font-src 'self' data:",
          "connect-src 'self'",
          "frame-ancestors 'none'",
          "base-uri 'self'"
        ],
        "; "
      )

    put_resp_header(conn, "content-security-policy", policy)
  end
end
