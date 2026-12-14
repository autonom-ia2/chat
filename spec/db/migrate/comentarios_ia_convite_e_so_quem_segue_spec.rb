require 'rails_helper'
require Rails.root.join('db/migrate/20261202213000_comentarios_ia_convite_e_so_quem_segue.rb')

# #3306: antes de tirar as colunas, o down pausa quem só entrega a quem segue, porque o código de antes entregaria a todos.
# O `up` e o `down` inteiros são exercidos pelo job "Migrations do lote" da CI, não aqui.
RSpec.describe ComentariosIaConviteESoQuemSegue do
  it 'pausa só quem entrega a quem segue' do
    create(:crm_meta_ads_comment_care, target_id: '1')
    create(:crm_meta_ads_comment_care, :so_quem_segue, target_id: '2')
    create(:crm_meta_ads_comment_care, target_id: '3', delivery: 'invite', invite_text: 'Segue a gente!')

    migration = described_class.new
    migration.suppress_messages { migration.send(:pausar_so_quem_segue) }

    expect(Crm::MetaAdsCommentCare.order(:target_id).pluck(:status)).to eq(%w[on paused on])
  end
end
