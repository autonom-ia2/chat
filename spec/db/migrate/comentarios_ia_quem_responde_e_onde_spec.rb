require 'rails_helper'
require Rails.root.join('db/migrate/20261202164500_comentarios_ia_quem_responde_e_onde.rb')

# #3306: antes de tirar as colunas, o down pausa quem não usa o privado, porque o código de antes só sabe mandar o privado.
# O `up` e o `down` inteiros (índice CONCURRENTLY) são exercidos pelo job "Migrations do lote" da CI, não aqui.
RSpec.describe ComentariosIaQuemRespondeEOnde do
  def linhas
    Crm::MetaAdsCommentCare.order(:target_id).pluck(:target_id, :status, :message)
  end

  it 'pausa só quem não usa o privado, guarda a mensagem que havia e não deixa nenhuma nula' do
    create(:crm_meta_ads_comment_care, target_id: '1', message: 'Oi!')
    create(:crm_meta_ads_comment_care, target_id: '2', message: 'Oi!', modes: %w[comment private])
    create(:crm_meta_ads_comment_care, target_id: '3', message: nil, phrases: [], modes: %w[comment])
    create(:crm_meta_ads_comment_care, target_id: '4', message: 'Guardada', modes: %w[comment])

    migration = described_class.new
    migration.suppress_messages { migration.send(:pausar_quem_nao_usa_o_privado) }

    expect(linhas).to eq([['1', 'on', 'Oi!'], ['2', 'on', 'Oi!'], ['3', 'paused', ''], ['4', 'paused', 'Guardada']])
  end
end
