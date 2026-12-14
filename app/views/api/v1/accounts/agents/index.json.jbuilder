# #3323: o e-mail do login único pode ser outro, pessoal; só quem cuida da equipe o vê.
manages_people = Current.account_user&.permission_granted?('people_manage')
login_emails = manages_people ? Autonomia::UserLink.login_emails_for(@agents) : {}

json.array! @agents do |agent|
  json.partial! 'api/v1/models/agent', formats: [:json], resource: agent
  json.autonomia_login_email login_emails[agent.id]
end
