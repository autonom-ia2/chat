require 'rails_helper'

# #3273 (T14, critério de pronto do ledger, T16 correção 2; T16 final): cada nome entre crases da instrução do Seguro
# Auto Justos é um nome real que o modelo VÊ: um parâmetro (ou valor de enum) das quatro ferramentas, uma chave do
# retorno delas ou o slug de uma delas. Um nome trocado faria o modelo preencher um campo que não existe, com a CI verde.
# O código de recusa NÃO conta: `recusar` registra o código e devolve ao modelo só o texto (`Native::Base#recusar`), então
# a instrução que cita um código fala de algo que o modelo nunca lê; ela descreve a situação pelo que o texto diz.
# Sem regex (regra de 20/09): o texto é cortado nas crases, e de `campo: true` vale o nome antes dos dois-pontos.
RSpec.describe Autonomia::Agents::Contratados::Instrucao do
  let(:modelo) { Autonomia::Agents::Contratados::MODELOS.fetch('seguro_auto_justos') }
  let(:texto) do
    marca = { 'modelo' => 'seguro_auto_justos', 'nome_agente' => 'Duda', 'nome_corretora' => 'Corretora Exemplo',
              'sobre_corretora' => 'Corretora de seguros desde 2010.' }
    described_class.renderizar(Autonomia::Agents::Agent.new(account: build_stubbed(:account), config: { 'contratado' => marca }),
                               hoje: Date.new(2026, 11, 28))
  end
  let(:ferramentas) do
    modelo[:ferramentas_nativas].map { |slug| Autonomia::Agents::Tools::Registry.all.find { |ferramenta| ferramenta.slug == slug } }
  end

  # As chaves que as ferramentas devolvem ao modelo (o retorno não sai dos `params`): `cotar_seguro_auto`
  # (`ResumoDaCotacaoAuto.json`, com `proposta_do_carro` = `{ situacao, instrucao }`, a situação lida de
  # `RespostaDaCotacaoAuto::SITUACOES`; a `Falta` com `instrucao`, `faltando`, `versoes` e `seguradoras`; o ajuste de
  # `CoberturasPedidas`), o plano (`PlanosDoAuto.resumo_do_plano`, também no `simular` e no `escolher`), o `aviso` da
  # simulação sem combinação e a proposta (`gerar_proposta_seguro_auto`, `RecusasDaPropostaAuto` com `max_parcelas`).
  let(:retorno) do
    %w[veiculo planos ajustes plano_do_pdf pdf_vai_junto renovacao condutor_jovem_no_preco ja_enviado aviso_renovacao
       faltando versoes usado plano nome preco_anual a_vista parcelado coberturas link_do_app parcelas total avisos max_parcelas
       instrucao seguradoras aviso proposta_do_carro situacao]
  end
  # O que não é nome de campo: as chaves dos planos (dados de cada cotação), o campo `interacao` e o encerramento da
  # resposta do agente, o atalho "o `escolher`" e o `#` de um título.
  let(:excecoes) { %w[roubo_e_furto terceiros completo personalizado ajuste_ interacao conversation_closed_for_now escolher #] }

  def entre_crases(texto)
    texto.split('`').each_slice(2).filter_map { |_fora, dentro| dentro&.split(':')&.first&.strip }.uniq
  end

  def nomes_dos_params(lista)
    lista.flat_map { |param| [param['name'], *Array(param['enum']).compact, *nomes_dos_params(Array(param['properties']))] }
  end

  it 'cada nome entre crases é parâmetro, retorno ou ferramenta real do Seguro Auto Justos, nunca código de recusa' do
    reais = nomes_dos_params(ferramentas.flat_map(&:params)) + retorno + modelo[:ferramentas_nativas] +
            Autonomia::Agents::Tools::Native::GerarPropostaSeguroAuto::AVISOS +
            Autonomia::Agents::Tools::Native::SeguroAuto::RespostaDaCotacaoAuto::SITUACOES.values

    expect(ferramentas).to all(be_present)
    expect(entre_crases(texto) - reais - excecoes).to eq([])
  end

  it 'os parâmetros da proposta que a instrução usa existem na ferramenta' do
    nomes = nomes_dos_params(Autonomia::Agents::Tools::Native::GerarPropostaSeguroAuto.params)

    expect(nomes).to include('plano', 'parcelas', 'email', 'telefone', 'inicio_vigencia', 'cliente_confirmou_resumo')
  end
end
