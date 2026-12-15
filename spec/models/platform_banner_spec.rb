require 'rails_helper'

# #3719 PR 4 (decisão 8) — o aviso da plataforma "Destaque no menu": o cartão no fim do menu, com o agente da oferta e o
# botão, fora da faixa da nuvem e dos anúncios de novidade.
RSpec.describe PlatformBanner do
  let(:chave) { Autonomia::PlanoDeAgente::AGENTE_DE_COTACAO }

  def destaque(**campos)
    described_class.new(banner_type: :destaque_no_menu, title: 'Cote seguro auto pelo WhatsApp',
                        banner_message: 'Cota nas seguradoras da sua corretora. {dias} dias grátis.', botao: 'Conhecer',
                        agente: chave, **campos)
  end

  it 'o destaque pede título, botão e um agente com oferta pelo menu' do
    expect(destaque).to be_valid
    expect(destaque(title: '')).not_to be_valid
    expect(destaque(botao: '')).not_to be_valid
    expect(destaque(agente: 'seguro_viagem_universal')).not_to be_valid
    expect(destaque(banner_message: 'x' * 121)).not_to be_valid
  end

  it 'a Prospecção também tem oferta pelo menu, com os dias grátis da página de preços dela (#3912 PR 4)' do
    prospeccao = Autonomia::PlanoDeAgente::PROSPECCAO
    destaque(agente: prospeccao, title: 'Ache empresas para vender', banner_message: '{dias} dias grátis.').save!

    expect(described_class.destaques_no_menu).to contain_exactly(
      include('agente' => prospeccao, 'dias' => Autonomia::PrecosDosAgentes.de(prospeccao).dias_gratis)
    )
  end

  it 'leva ao painel os destaques ativos, com os dias grátis da página de preços no lugar de {dias}' do
    destaque.save!
    destaque(active: false).save!

    expect(described_class.destaques_no_menu).to contain_exactly(
      include('agente' => chave, 'botao' => 'Conhecer', 'dias' => Autonomia::PrecosDosAgentes.de(chave).dias_gratis)
    )
  end
end
