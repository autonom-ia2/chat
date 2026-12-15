require 'rails_helper'
require Rails.root.join('db/migrate/20261215121547_marcar_canais_de_site_que_ja_estavam_no_ar.rb')

# #3931 — os canais que já estavam no ar (ou podem estar, sem o sinal ter visto) não recebem o aviso como novidade.
RSpec.describe MarcarCanaisDeSiteQueJaEstavamNoAr do
  around do |example|
    verbose = ActiveRecord::Migration.verbose
    ActiveRecord::Migration.verbose = false
    example.run
  ensure
    ActiveRecord::Migration.verbose = verbose
  end

  def canal(criado_em, **campos)
    create(:channel_widget, created_at: Time.find_zone('UTC').parse(criado_em), **campos)
  end

  def rodar
    ActiveRecord::Base.connection.execute('SET LOCAL TIME ZONE \'America/Sao_Paulo\'')
    described_class.new.up
  end

  it 'marca os criados antes de 15/12 e os que o sinal já viu; o novo, ainda não visto, fica sem marca', :aggregate_failures do
    antigo = canal('2026-12-14 23:59:59')
    visto = canal('2026-12-15 10:00:00', site_last_seen_at: Time.find_zone('UTC').parse('2026-12-15 11:00:00'))
    novo = canal('2026-12-15 00:00:00')
    rodar

    expect(antigo.reload.site_aviso_no_ar_em).to be_within(1.minute).of(Time.current)
    expect(visto.reload.site_aviso_no_ar_em).to be_within(1.minute).of(Time.current)
    expect(novo.reload.site_aviso_no_ar_em).to be_nil
  end

  it 'rodar de novo não troca a data de quem já tem, e updated_at fica como está', :aggregate_failures do
    antes = Time.find_zone('UTC').parse('2026-12-15 12:00:00')
    antigo = canal('2026-12-01 10:00:00', site_aviso_no_ar_em: antes, updated_at: antes)
    rodar

    expect(antigo.reload).to have_attributes(site_aviso_no_ar_em: antes, updated_at: antes)
  end
end
