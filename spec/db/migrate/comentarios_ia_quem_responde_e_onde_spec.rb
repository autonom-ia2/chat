require 'rails_helper'
require Rails.root.join('db/migrate/20261202164500_comentarios_ia_quem_responde_e_onde.rb')

# #3306: quem responde e onde, no cuidado dos comentários. O cuidado que já existe não muda; o down pausa quem não usa o
# privado, porque o código de antes só sabe mandar o privado.
RSpec.describe ComentariosIaQuemRespondeEOnde do
  around do |example|
    verbose = ActiveRecord::Migration.verbose
    ActiveRecord::Migration.verbose = false
    example.run
  ensure
    # Deixa o banco de teste como o schema.rb, também quando o exemplo falha no meio.
    described_class.new.migrate(:up) unless connection.column_exists?(tabela, :modes)
    Crm::MetaAdsCommentCare.reset_column_information
    ActiveRecord::Migration.verbose = verbose
  end

  let(:connection) { ActiveRecord::Base.connection }
  let(:tabela) { :crm_meta_ads_comment_cares }

  def retrato
    [connection.columns(tabela).to_h { |coluna| [coluna.name, [coluna.sql_type, coluna.null, coluna.default]] },
     connection.indexes(tabela).map(&:name).sort, connection.foreign_keys(tabela).map { |chave| [chave.column, chave.on_delete] }.sort]
  end

  def linhas
    connection.select_rows("SELECT target_id, status, message FROM #{tabela} ORDER BY target_id")
  end

  it 'o down pausa quem não usa o privado e o up volta como o schema.rb, com os de antes só no privado', :aggregate_failures do
    create(:crm_meta_ads_comment_care, target_id: '1', message: 'Oi!')
    create(:crm_meta_ads_comment_care, target_id: '2', message: 'Oi!', modes: %w[comment private])
    create(:crm_meta_ads_comment_care, target_id: '3', message: nil, phrases: [], modes: %w[comment])
    create(:crm_meta_ads_comment_care, target_id: '4', message: 'Guardada', modes: %w[comment])
    do_schema = retrato

    described_class.new.migrate(:down)
    expect(linhas).to eq([['1', 'on', 'Oi!'], ['2', 'on', 'Oi!'], ['3', 'paused', ''], ['4', 'paused', 'Guardada']])
    expect(connection.columns(tabela).map(&:name)).not_to include('modes', 'agent_id', 'public_answers_count')

    described_class.new.migrate(:up)
    expect(retrato).to eq(do_schema)
    expect(connection.select_values("SELECT DISTINCT modes::text FROM #{tabela}")).to eq(['["private"]'])
  end
end
