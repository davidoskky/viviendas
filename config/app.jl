using Genie

Genie.config.app_env = ENV["JULIA_ENV"] |> strip |> lowercase
Genie.config.server_host = "0.0.0.0"
Genie.config.server_port = 8000
Genie.config.run_as_server = true
Genie.config.websockets_server = false

Genie.config.secret_token = get(ENV, "SECRET_KEY", "dev_secret_change_in_production")

Genie.config.log_level = Logging.Info
Genie.config.log_to_file = false
