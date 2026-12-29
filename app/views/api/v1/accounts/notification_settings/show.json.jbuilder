json.id @notification_setting.id
json.user_id @notification_setting.user_id
json.account_id @notification_setting.account_id
json.all_email_flags @notification_setting.all_email_flags
json.selected_email_flags @notification_setting.selected_email_flags
json.all_push_flags @notification_setting.all_push_flags
json.selected_push_flags @notification_setting.selected_push_flags
# Os aparelhos desta pessoa que recebem o aviso, por tipo. Vazio: nenhum navegador nem celular está inscrito (#4082).
json.push_subscriptions @notification_setting.user.notification_subscriptions.group(:subscription_type).count
