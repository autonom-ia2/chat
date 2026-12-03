login_emails = Autonomia::UserLink.login_emails_for(@agents)

json.array! @agents do |agent|
  json.partial! 'api/v1/models/agent', formats: [:json], resource: agent
  json.autonomia_login_email login_emails[agent.id]
end
