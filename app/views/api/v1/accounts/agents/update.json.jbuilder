json.partial! 'api/v1/models/agent', formats: [:json], resource: @agent
json.autonomia_login_email Autonomia::UserLink.login_emails_for([@agent])[@agent.id]
