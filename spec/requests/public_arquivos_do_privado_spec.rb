require 'rails_helper'

RSpec.describe 'Links antigos do arquivo do privado' do
  let(:blob) { ActiveStorage::Blob.create_and_upload!(io: StringIO.new('%PDF-1.4'), filename: 'guia.pdf', content_type: 'application/pdf') }

  it 'leva direto ao arquivo' do
    get "/arquivo/#{blob.signed_id(purpose: :arquivo_do_privado)}"

    expect(response).to have_http_status(:redirect)
    expect(response.location).to include('/rails/active_storage/blobs/')
  end

  it 'não abre com o id de outro propósito' do
    get "/arquivo/#{blob.signed_id}"

    expect(response).to have_http_status(:not_found)
  end
end
