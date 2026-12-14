# frozen_string_literal: true

require 'rails_helper'

RSpec.describe 'Product invitation validation', type: :request do
  def invite(token:, created_at:)
    create(:account, custom_attributes: {
             'autonomia_pending_agent_invitations' => {
               'ana@example.com' => {
                 'invitation_url' => "https://chat.example.com/accept-invitation?client_id=chat2you&token=#{token}",
                 'created_at' => created_at.iso8601
               }
             }
           })
  end

  def validate(token)
    get '/api/v1/autonomia/product-invitations/validate', params: { token: token }
    response.parsed_body
  end

  # #3323: the Auth issues the invitation for 7 days and writes that date in the email.
  it 'accepts an invitation for the same 7 days the email promises' do
    invite(token: 'six-days', created_at: 6.days.ago)

    expect(validate('six-days')).to include('valid' => true, 'expires_in_hours' => 168)
    expect(response).to have_http_status(:ok)
  end

  it 'refuses it as expired after 7 days' do
    invite(token: 'eight-days', created_at: 8.days.ago)

    expect(validate('eight-days')).to include('valid' => false, 'reason' => 'expired')
    expect(response).to have_http_status(:gone)
  end

  it 'refuses as invalid a token that is not pending anymore' do
    invite(token: 'other', created_at: 1.hour.ago)

    expect(validate('used')).to eq('valid' => false, 'reason' => 'invalid')
    expect(response).to have_http_status(:not_found)
  end

  it 'refuses a blank token' do
    expect(validate('')).to eq('valid' => false, 'reason' => 'invalid')
  end
end
