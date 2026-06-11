using Genie
using Logging

Genie.config.app_env = "prod"
Genie.config.run_as_server = true
Genie.config.log_level = Logging.Warn
