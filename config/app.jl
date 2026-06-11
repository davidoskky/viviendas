using Genie
using Logging

Genie.config.app_env           = get(ENV, "JULIA_ENV", "dev") |> strip |> lowercase
Genie.config.server_host       = "0.0.0.0"
Genie.config.server_port       = 8000
Genie.config.websockets_server = false
Genie.config.log_to_file       = false
Genie.config.watch             = false
