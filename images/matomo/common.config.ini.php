; <?php exit; ?> DO NOT REMOVE THIS LINE
; Settings that come with the image. config.ini.php is read after this file.

[General]
; The ingress ends HTTPS, and says who the client is in X-Real-IP, which a
; client cannot set itself.
assume_secure_protocol = 1
force_ssl = 1
proxy_client_headers[] = HTTP_X_REAL_IP

; matomo-archive makes the reports.
enable_browser_archiving_triggering = 0

; The install wizard is open to anyone, so it is off unless the App sets
; MATOMO_INSTALLER to enabled (matomo-migrate). Without it, a lost config
; volume does not put the wizard back.
enable_installer = 0

; Matomo and its plugins come with the image.
enable_auto_update = 0
enable_update_communication = 0

; There is no mail server to send with.
emails_enabled = 0

; Logging in with Keycloak. Settings here cannot be changed in the web UI.
; The client secret is set there, under System, General settings, RebelOIDC.
[RebelOIDC]
discoveryUrl = "https://sso.tg.no/realms/wannabe/.well-known/openid-configuration"
clientId = "sys-k8s-prod-matomo"
scope = "openid email profile roles"
; Crew get an account the first time, and see no site until given access.
allowSignup = 1
allowedRole = "crew"
; A password of its own would outlive the role.
disablePasswordChange = 1
; Who logs in with Keycloak has no password to confirm with.
disablePasswordConfirmation = 1
