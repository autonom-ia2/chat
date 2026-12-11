require 'rails_helper'

# #3700: o número de cartão (e, na descrição, o de CPF) que a visão deixar escapar não chega ao anexo. Os números
# daqui são os de teste públicos das bandeiras e o CPF de exemplo da Receita, nunca de cliente.
RSpec.describe Crm::Ai::NumerosSensiveis do
  describe '.ocultar' do
    it 'esconde o número de cartão, com ou sem separador', :aggregate_failures do
      expect(described_class.ocultar('cartão Visa 4111 1111 1111 1111, validade 12/28')).to eq('cartão Visa [cartão final 1111], validade 12/28')
      expect(described_class.ocultar('5555-5555-5555-4444')).to eq('[cartão final 4444]')
      expect(described_class.ocultar('Amex 3782 822463 10005')).to eq('Amex [cartão final 0005]')
    end

    it 'o código de segurança colado no fim some junto, e os finais são os do cartão', :aggregate_failures do
      expect(described_class.ocultar('4111 1111 1111 1111 123')).to eq('[cartão final 1111]')
      # Os 19 dígitos juntos também passam no Luhn: os finais continuam os do cartão.
      expect(described_class.ocultar('4111 1111 1111 1111 102, validade 12/28')).to eq('[cartão final 1111], validade 12/28')
      expect(described_class.ocultar('Amex 3782 822463 10005 1230')).to eq('Amex [cartão final 0005]')
    end

    it 'acha o cartão com espaço duplo, quebra de linha ou espaço não separável, e depois de um telefone', :aggregate_failures do
      expect(described_class.ocultar("4111  1111\n1111\u00A01111")).to eq('[cartão final 1111]')
      expect(described_class.ocultar('+55 11 98765-4321 4111 1111 1111 1111')).to eq('+55 11 98765-4321 [cartão final 1111]')
      expect(described_class.ocultar("4111  1111  1111  1111\n5555 5555 5555 4444")).to eq("[cartão final 1111]\n[cartão final 4444]")
      expect(described_class.ocultar('+55 11 98765-4374', cpf: true)).to eq('+55 11 98765-4374')
    end

    it 'esconde o CPF só quando pedido, deixando os dois últimos dígitos', :aggregate_failures do
      expect(described_class.ocultar('CNH com CPF 111.444.777-35', cpf: true)).to eq('CNH com CPF [número terminado em 35]')
      expect(described_class.ocultar('CNH com CPF 111.444.777-35')).to eq('CNH com CPF 111.444.777-35')
    end

    it 'deixa o que ajuda o atendimento e não é cartão nem CPF', :aggregate_failures do
      texto = 'boleto de R$ 1.234,56, vence 10/01/2027, CEP 01310-100, placa ABC1D23, telefone +55 11 98765-4321'
      expect(described_class.ocultar(texto, cpf: true)).to eq(texto)
      expect(described_class.ocultar('4111 1111 1111 1112')).to eq('4111 1111 1111 1112')
      expect(described_class.ocultar('000.000.000-00', cpf: true)).to eq('000.000.000-00')
      expect(described_class.ocultar(nil)).to be_nil
    end

    it 'não corta a linha digitável do boleto nem a chave da nota', :aggregate_failures do
      boleto = 'linha 23793.38128  60007.827136  95000.063305  9 86150000010000'
      chave = 'chave 3526 1212 3456 7800 0195 5500 1000 0012 3410 0012 3459'
      expect(described_class.ocultar(boleto, cpf: true)).to eq(boleto)
      expect(described_class.ocultar(chave, cpf: true)).to eq(chave)
    end
  end

  describe '.ocultar_gravados' do
    let(:account) { create(:account) }
    let(:mensagem) { create(:message, account: account) }

    it 'só conta sem aplicar, e troca com aplicar', :aggregate_failures do
      com_cartao = anexar_imagem(mensagem, meta: { 'ai_caption' => 'cartão 4111 1111 1111 1111', 'crm_ai_image_done' => true })
      do_guia = anexar_imagem(mensagem, meta: { 'guia_texto_da_imagem' => 'CPF 111.444.777-35 cartão 5555555555554444' })
      limpo = anexar_imagem(mensagem, meta: { 'ai_caption' => 'foto de um para-choque amassado' })
      # A foto mandada como documento: o Guia a lê pelo tipo do arquivo e grava no anexo de arquivo.
      como_arquivo = mensagem.attachments.create!(account: account, file_type: :file, external_url: 'https://exemplo.invalid/foto.jpg',
                                                  meta: { 'guia_texto_da_imagem' => 'cartão 4111 1111 1111 1111' })

      expect(described_class.ocultar_gravados).to eq(lidos: 4, com_numero: 3)
      expect(com_cartao.reload.meta['ai_caption']).to eq('cartão 4111 1111 1111 1111')

      expect(described_class.ocultar_gravados(aplicar: true)).to eq(lidos: 4, com_numero: 3)
      expect(com_cartao.reload.meta).to include('ai_caption' => 'cartão [cartão final 1111]', 'crm_ai_image_done' => true)
      expect(do_guia.reload.meta['guia_texto_da_imagem']).to eq('CPF 111.444.777-35 cartão [cartão final 1111]')
      expect(limpo.reload.meta['ai_caption']).to eq('foto de um para-choque amassado')
      expect(como_arquivo.reload.meta['guia_texto_da_imagem']).to eq('cartão [cartão final 1111]')
    end
  end
end
