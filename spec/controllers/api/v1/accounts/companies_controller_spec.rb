require 'rails_helper'

RSpec.describe 'Companies API', type: :request do
  let(:account) { create(:account) }
  let(:per_page) { Api::V1::Accounts::CompaniesController::RESULTS_PER_PAGE }

  before { account.enable_features!(:companies) }

  describe 'GET /api/v1/accounts/:account_id/companies/:company_id/conversations' do
    # Fork (upgrade 4.19.1): as 20 mais recentes pela última atividade, sem páginas e sem a ordem pedida, como as telas
    # do CRM esperam. O exemplo do upstream (ordem por última mensagem) passava por coincidência (#3617).
    it 'returns the 20 most recent conversations by last activity, ignoring the requested order' do
      admin = create(:user, account: account, role: :administrator)
      company = create(:company, account: account)
      contact = create(:contact, account: account, company: company)
      conversas = Array.new(21) { create(:conversation, account: account, contact: contact) }
      conversas.each_with_index { |conversa, dias| conversa.update!(last_activity_at: dias.days.ago) }
      create(:conversation, account: account)

      get "/api/v1/accounts/#{account.id}/companies/#{company.id}/conversations",
          params: { sort_by: 'last_message_at_asc', page: 2 }, headers: admin.create_new_auth_token

      expect(response).to have_http_status(:success)
      expect(response.parsed_body.fetch('payload').pluck('id')).to eq(conversas.first(20).map(&:display_id))
    end
  end

  describe 'GET /api/v1/accounts/{account.id}/companies' do
    context 'when it is an unauthenticated user' do
      it 'returns unauthorized' do
        get "/api/v1/accounts/#{account.id}/companies"
        expect(response).to have_http_status(:unauthorized)
      end
    end

    context 'when it is an authenticated user' do
      let(:admin) { create(:user, account: account, role: :administrator) }
      let!(:company1) { create(:company, name: 'Company 1', account: account) }
      let!(:company2) { create(:company, account: account) }

      it 'returns all companies' do
        get "/api/v1/accounts/#{account.id}/companies",
            headers: admin.create_new_auth_token,
            as: :json
        expect(response).to have_http_status(:success)
        response_body = response.parsed_body
        expect(response_body['payload'].size).to eq(2)
        expect(response_body['payload'].map { |c| c['name'] }).to contain_exactly(company1.name, company2.name)
      end

      it 'returns companies with pagination' do
        create_list(:company, per_page + 5, account: account)

        get "/api/v1/accounts/#{account.id}/companies",
            params: { page: 1 },
            headers: admin.create_new_auth_token,
            as: :json

        expect(response).to have_http_status(:success)
        response_body = response.parsed_body
        expect(response_body['payload'].size).to eq(per_page)
        expect(response_body['meta']['total_count']).to eq(per_page + 7)
        expect(response_body['meta']['page']).to eq(1)
      end

      it 'returns second page of companies' do
        create_list(:company, per_page + 5, account: account)
        get "/api/v1/accounts/#{account.id}/companies",
            params: { page: 2 },
            headers: admin.create_new_auth_token,
            as: :json
        expect(response).to have_http_status(:success)
        response_body = response.parsed_body
        expect(response_body['payload'].size).to eq(7)
        expect(response_body['meta']['total_count']).to eq(per_page + 7)
        expect(response_body['meta']['page']).to eq(2)
      end

      it 'returns companies with contacts_count' do
        company_with_contacts = create(:company, name: 'Company With Contacts', account: account)
        create_list(:contact, 5, company: company_with_contacts, account: account)

        get "/api/v1/accounts/#{account.id}/companies",
            headers: admin.create_new_auth_token,
            as: :json

        expect(response).to have_http_status(:success)
        response_body = response.parsed_body
        company_data = response_body['payload'].find { |c| c['id'] == company_with_contacts.id }
        expect(company_data['contacts_count']).to eq(5)
      end

      it 'does not return companies from other accounts' do
        other_account = create(:account)
        create(:company, name: 'Other Account Company', account: other_account)
        create(:company, name: 'My Company', account: account)
        get "/api/v1/accounts/#{account.id}/companies",
            headers: admin.create_new_auth_token,
            as: :json

        expect(response).to have_http_status(:success)
        response_body = response.parsed_body
        expect(response_body['payload'].size).to eq(3)
        expect(response_body['payload'].map { |c| c['name'] }).not_to include('Other Account Company')
      end

      it 'sorts companies by contacts_count in ascending order' do
        company_with_5 = create(:company, name: 'Company with 5', account: account)
        company_with_2 = create(:company, name: 'Company with 2', account: account)
        company_with_10 = create(:company, name: 'Company with 10', account: account)
        create_list(:contact, 5, company: company_with_5, account: account)
        create_list(:contact, 2, company: company_with_2, account: account)
        create_list(:contact, 10, company: company_with_10, account: account)

        get "/api/v1/accounts/#{account.id}/companies",
            params: { sort: 'contacts_count' },
            headers: admin.create_new_auth_token,
            as: :json
        expect(response).to have_http_status(:success)
        response_body = response.parsed_body
        company_ids = response_body['payload'].map { |c| c['id'] }

        expect(company_ids.index(company_with_2.id)).to be < company_ids.index(company_with_5.id)
        expect(company_ids.index(company_with_5.id)).to be < company_ids.index(company_with_10.id)
      end

      it 'sorts companies by contacts_count in descending order' do
        company_with_5 = create(:company, name: 'Company with 5', account: account)
        company_with_2 = create(:company, name: 'Company with 2', account: account)
        company_with_10 = create(:company, name: 'Company with 10', account: account)
        create_list(:contact, 5, company: company_with_5, account: account)
        create_list(:contact, 2, company: company_with_2, account: account)
        create_list(:contact, 10, company: company_with_10, account: account)

        get "/api/v1/accounts/#{account.id}/companies",
            params: { sort: '-contacts_count' },
            headers: admin.create_new_auth_token,
            as: :json
        expect(response).to have_http_status(:success)
        response_body = response.parsed_body
        company_ids = response_body['payload'].map { |c| c['id'] }

        expect(company_ids.index(company_with_10.id)).to be < company_ids.index(company_with_5.id)
        expect(company_ids.index(company_with_5.id)).to be < company_ids.index(company_with_2.id)
      end
    end
  end

  describe 'GET /api/v1/accounts/{account.id}/companies/search' do
    context 'when it is an unauthenticated user' do
      it 'returns unauthorized' do
        get "/api/v1/accounts/#{account.id}/companies/search"
        expect(response).to have_http_status(:unauthorized)
      end
    end

    context 'when it is an authenticated user' do
      let(:admin) { create(:user, account: account, role: :administrator) }

      it 'returns error when q parameter is missing' do
        get "/api/v1/accounts/#{account.id}/companies/search",
            headers: admin.create_new_auth_token,
            as: :json
        expect(response).to have_http_status(:unprocessable_entity)
        expect(response.parsed_body['error']).to eq('Specify search string with parameter q')
      end

      it 'searches companies by name' do
        create(:company, name: 'Acme Corp', domain: 'acme.com', account: account)
        create(:company, name: 'Tech Solutions', domain: 'tech.com', account: account)
        create(:company, name: 'Global Inc', domain: 'global.com', account: account)

        get "/api/v1/accounts/#{account.id}/companies/search",
            params: { q: 'tech' },
            headers: admin.create_new_auth_token,
            as: :json
        expect(response).to have_http_status(:success)
        response_body = response.parsed_body
        expect(response_body['payload'].size).to eq(1)
        expect(response_body['payload'].first['name']).to eq('Tech Solutions')
      end

      it 'searches companies by domain' do
        create(:company, name: 'Acme Corp', domain: 'acme.com', account: account)
        create(:company, name: 'Tech Solutions', domain: 'tech.com', account: account)
        create(:company, name: 'Global Inc', domain: 'global.com', account: account)

        get "/api/v1/accounts/#{account.id}/companies/search",
            params: { q: 'acme.com' },
            headers: admin.create_new_auth_token,
            as: :json

        expect(response).to have_http_status(:success)
        response_body = response.parsed_body
        expect(response_body['payload'].size).to eq(1)
        expect(response_body['payload'].first['domain']).to eq('acme.com')
      end

      it 'search is case insensitive' do
        create(:company, name: 'Acme Corp', domain: 'acme.com', account: account)
        get "/api/v1/accounts/#{account.id}/companies/search",
            params: { q: 'ACME' },
            headers: admin.create_new_auth_token,
            as: :json
        expect(response).to have_http_status(:success)
        response_body = response.parsed_body

        expect(response_body['payload'].size).to eq(1)
      end

      it 'returns empty array when no companies match search' do
        create(:company, name: 'Acme Corp', domain: 'acme.com', account: account)
        get "/api/v1/accounts/#{account.id}/companies/search",
            params: { q: 'nonexistent' },
            headers: admin.create_new_auth_token,
            as: :json
        expect(response).to have_http_status(:success)
        response_body = response.parsed_body
        expect(response_body['payload'].size).to eq(0)
        expect(response_body['meta']['total_count']).to eq(0)
      end
    end
  end

  describe 'GET /api/v1/accounts/{account.id}/companies/{id}' do
    context 'when it is an unauthenticated user' do
      it 'returns unauthorized' do
        company = create(:company, account: account)
        get "/api/v1/accounts/#{account.id}/companies/#{company.id}"
        expect(response).to have_http_status(:unauthorized)
      end
    end

    context 'when it is an authenticated user' do
      let(:admin) { create(:user, account: account, role: :administrator) }
      let(:company) { create(:company, account: account) }

      it 'returns the company' do
        get "/api/v1/accounts/#{account.id}/companies/#{company.id}",
            headers: admin.create_new_auth_token,
            as: :json
        expect(response).to have_http_status(:success)
        response_body = response.parsed_body
        expect(response_body['payload']['name']).to eq(company.name)
        expect(response_body['payload']['id']).to eq(company.id)
      end

      it 'returns the supported city without exposing unrelated additional metadata' do
        company.update!(additional_attributes: { 'city' => 'Belo Horizonte', 'internal_note' => 'Not part of the public profile' })
        get "/api/v1/accounts/#{account.id}/companies/#{company.id}", headers: admin.create_new_auth_token, as: :json
        expect(response).to have_http_status(:success)
        expect(response.parsed_body.dig('payload', 'additional_attributes')).to eq('city' => 'Belo Horizonte')
      end

      it 'returns company custom attributes' do
        company.update!(custom_attributes: { 'plan' => 'enterprise' })

        get "/api/v1/accounts/#{account.id}/companies/#{company.id}",
            headers: admin.create_new_auth_token,
            as: :json

        expect(response).to have_http_status(:success)
        expect(response.parsed_body['payload']['custom_attributes']).to eq('plan' => 'enterprise')
      end
    end
  end

  describe 'POST /api/v1/accounts/{account.id}/companies' do
    context 'when it is an unauthenticated user' do
      it 'returns unauthorized' do
        post "/api/v1/accounts/#{account.id}/companies"
        expect(response).to have_http_status(:unauthorized)
      end
    end

    context 'when it is an authenticated user' do
      let(:admin) { create(:user, account: account, role: :administrator) }
      let(:valid_params) do
        {
          company: {
            name: 'New Company',
            domain: 'newcompany.com',
            description: 'A new company'
          }
        }
      end

      it 'creates a new company' do
        expect do
          post "/api/v1/accounts/#{account.id}/companies",
               params: valid_params,
               headers: admin.create_new_auth_token,
               as: :json
        end.to change(Company, :count).by(1)

        expect(response).to have_http_status(:success)
        response_body = response.parsed_body
        expect(response_body['payload']['name']).to eq('New Company')
        expect(response_body['payload']['domain']).to eq('newcompany.com')
      end

      it 'returns error for invalid params' do
        invalid_params = { company: { name: '' } }

        post "/api/v1/accounts/#{account.id}/companies",
             params: invalid_params,
             headers: admin.create_new_auth_token,
             as: :json
        expect(response).to have_http_status(:unprocessable_entity)
      end
    end
  end

  describe 'PATCH /api/v1/accounts/{account.id}/companies/{id}' do
    context 'when it is an unauthenticated user' do
      it 'returns unauthorized' do
        company = create(:company, account: account)
        patch "/api/v1/accounts/#{account.id}/companies/#{company.id}"
        expect(response).to have_http_status(:unauthorized)
      end
    end

    context 'when it is an authenticated user' do
      let(:admin) { create(:user, account: account, role: :administrator) }
      let(:company) { create(:company, account: account) }
      let(:update_params) do
        {
          company: {
            name: 'Updated Company Name',
            domain: 'updated.com'
          }
        }
      end

      it 'updates the company' do
        patch "/api/v1/accounts/#{account.id}/companies/#{company.id}",
              params: update_params,
              headers: admin.create_new_auth_token,
              as: :json
        expect(response).to have_http_status(:success)
        response_body = response.parsed_body
        expect(response_body['payload']['name']).to eq('Updated Company Name')
        expect(response_body['payload']['domain']).to eq('updated.com')
      end

      it 'reads and updates a company whose optional additional metadata is null' do
        # The database column is nullable; reproduce a stored legacy row without normalizing it first.
        company.additional_attributes = nil
        company.save!(validate: false)
        get "/api/v1/accounts/#{account.id}/companies/#{company.id}", headers: admin.create_new_auth_token, as: :json
        expect(response).to have_http_status(:success)
        expect(response.parsed_body.dig('payload', 'additional_attributes')).to eq({})
        patch "/api/v1/accounts/#{account.id}/companies/#{company.id}",
              params: { company: { additional_attributes: { city: 'Belo Horizonte' } } }, headers: admin.create_new_auth_token, as: :json
        expect(response).to have_http_status(:success)
        expect(company.reload.additional_attributes).to eq('city' => 'Belo Horizonte')
      end

      it 'updates or clears the city without replacing unrelated additional metadata' do
        company.update!(additional_attributes: { 'city' => 'Original', 'internal_note' => 'Preserve' })
        patch "/api/v1/accounts/#{account.id}/companies/#{company.id}",
              params: { company: { additional_attributes: { city: 'Updated' } } }, headers: admin.create_new_auth_token, as: :json
        expect(response).to have_http_status(:success)
        expect(company.reload.additional_attributes).to eq('city' => 'Updated', 'internal_note' => 'Preserve')
        patch "/api/v1/accounts/#{account.id}/companies/#{company.id}",
              params: { company: { additional_attributes: { city: nil } } }, headers: admin.create_new_auth_token, as: :json
        expect(response).to have_http_status(:success)
        expect(company.reload.additional_attributes).to eq('city' => nil, 'internal_note' => 'Preserve')
      end

      it 'merges custom attributes without removing existing attributes' do
        company.update!(custom_attributes: { 'plan' => 'startup', 'region' => 'us' })

        patch "/api/v1/accounts/#{account.id}/companies/#{company.id}",
              params: { company: { custom_attributes: { 'plan' => 'enterprise' } } },
              headers: admin.create_new_auth_token,
              as: :json

        expect(response).to have_http_status(:success)
        expect(company.reload.custom_attributes).to eq('plan' => 'enterprise', 'region' => 'us')
        expect(response.parsed_body['payload']['custom_attributes']).to eq('plan' => 'enterprise', 'region' => 'us')
      end
    end
  end

  describe 'POST /api/v1/accounts/{account.id}/companies/{id}/destroy_custom_attributes' do
    let(:company) { create(:company, account: account, custom_attributes: { 'plan' => 'enterprise', 'region' => 'us' }) }

    context 'when it is an authenticated user' do
      let(:admin) { create(:user, account: account, role: :administrator) }

      it 'removes selected company custom attributes' do
        post "/api/v1/accounts/#{account.id}/companies/#{company.id}/destroy_custom_attributes",
             params: { custom_attributes: ['plan'] },
             headers: admin.create_new_auth_token,
             as: :json

        expect(response).to have_http_status(:success)
        expect(company.reload.custom_attributes).to eq('region' => 'us')
        expect(response.parsed_body['payload']['custom_attributes']).to eq('region' => 'us')
      end
    end
  end

  describe 'DELETE /api/v1/accounts/{account.id}/companies/{id}/avatar' do
    let(:company) { create(:company, account: account) }

    context 'when it is an authenticated administrator' do
      let(:admin) { create(:user, account: account, role: :administrator) }

      before do
        company.avatar.attach(io: Rails.root.join('spec/assets/avatar.png').open, filename: 'avatar.png', content_type: 'image/png')
      end

      it 'deletes the company avatar' do
        delete "/api/v1/accounts/#{account.id}/companies/#{company.id}/avatar",
               headers: admin.create_new_auth_token,
               as: :json

        expect(response).to have_http_status(:success)
        expect { company.avatar.attachment.reload }.to raise_error(ActiveRecord::RecordNotFound)
        expect(response.parsed_body['payload']['avatar_url']).to be_blank
      end
    end
  end

  describe 'DELETE /api/v1/accounts/{account.id}/companies/{id}' do
    context 'when it is an unauthenticated user' do
      it 'returns unauthorized' do
        company = create(:company, account: account)
        delete "/api/v1/accounts/#{account.id}/companies/#{company.id}"
        expect(response).to have_http_status(:unauthorized)
      end
    end

    context 'when it is an authenticated administrator' do
      let(:admin) { create(:user, account: account, role: :administrator) }
      let(:company) { create(:company, account: account) }

      it 'deletes a small company right away and clears its contacts' do
        contact = create(:contact, account: account, company: company)

        expect do
          delete "/api/v1/accounts/#{account.id}/companies/#{company.id}",
                 headers: admin.create_new_auth_token,
                 as: :json
        end.not_to have_enqueued_job(Companies::DeleteJob)

        expect(response).to have_http_status(:ok)
        expect(Company.exists?(company.id)).to be(false)
        expect(contact.reload.company_id).to be_nil
      end

      it 'enqueues deletion of a company with more contacts than one batch and answers accepted' do
        stub_const('Companies::DeleteJob::BATCH_SIZE', 1)
        create_list(:contact, 2, account: account, company: company)

        expect do
          delete "/api/v1/accounts/#{account.id}/companies/#{company.id}",
                 headers: admin.create_new_auth_token,
                 as: :json
        end.to have_enqueued_job(Companies::DeleteJob).with(company_id: company.id)

        expect(response).to have_http_status(:accepted)
        expect(Company.exists?(company.id)).to be(true)
      end
    end

    context 'when it is a regular agent' do
      let(:agent) { create(:user, account: account, role: :agent) }
      let(:company) { create(:company, account: account) }

      it 'returns unauthorized' do
        delete "/api/v1/accounts/#{account.id}/companies/#{company.id}",
               headers: agent.create_new_auth_token,
               as: :json
        expect(response).to have_http_status(:unauthorized)
      end
    end
  end
end
