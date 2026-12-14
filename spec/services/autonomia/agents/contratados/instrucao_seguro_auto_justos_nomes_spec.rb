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

  # As chaves que a COTAÇÃO devolve ao modelo saem do código: `ResumoDaCotacaoAuto.json` de uma cotação montada em
  # memória, com todos os campos opcionais ligados (o plano vem de `PlanosDoAuto.resumo_do_plano`, o mesmo do `simular`
  # e do `escolher`, com `a_vista` e `parcelado` de `de`, `ate`, `total` e `parcela`; os avisos vão em `extra`, montado
  # pela própria `RespostaDaCotacaoAuto.extra` e `.aviso_da_situacao`, as mesmas que o `responder` usa). Chave nova ou
  # renomeada no código entra ou sai daqui sozinha.
  let(:cotacao_de_amostra) do
    precos = { 'total' => 100, 'a_vista' => 90, 'faixas' => [{ 'de' => 1, 'ate' => 10, 'total' => 100, 'parcela' => 10 }] }
    Autonomia::Agents::CotacaoDeAuto.new(
      veiculo: { 'marca' => 'Marca', 'modelo' => 'Modelo', 'ano_modelo' => 2020 }, opcoes: {},
      condicoes: { 'renovacao' => true, 'under_24' => true, 'personalizado_recusado' => true }, gravado: { 'chave' => 'completo' },
      planos: [{ 'chave' => 'completo', 'nome' => 'Completo', 'selecao' => {}, 'precos' => precos },
               { 'chave' => 'personalizado', 'nome' => 'Personalizado', 'selecao' => {}, 'precos' => precos }]
    )
  end
  let(:retorno_da_cotacao) do
    resposta = Autonomia::Agents::Tools::Native::SeguroAuto::RespostaDaCotacaoAuto
    extra = resposta.extra(proposta_do_carro: resposta.aviso_da_situacao(resposta::SITUACOES.fetch(:em_curso)),
                           aviso_plano: resposta::AVISO_PLANO)
    json = Autonomia::Agents::Tools::Native::SeguroAuto::ResumoDaCotacaoAuto
           .json(cotacao_de_amostra, pdf_vai_junto: true, ja_enviado: true, aviso_renovacao: true, extra: extra)
    chaves_de(JSON.parse(json))
  end
  # As chaves de cada ajuste também saem do código: `CoberturasPedidas.aplicar` sobre as opções da cotação real anonimizada,
  # com um pedido entre duas opções (`opcao_acima`, #3287) e um fora do formato (`motivo`). Chave nova no ajuste entra
  # daqui sozinha.
  let(:retorno_dos_ajustes) do
    cotacao = Autonomia::Seguradoras::Justos::Recortes.cotacao(JSON.parse(file_fixture('justos/cotacao_v2.json').read))
    completo = cotacao['plans'].find { |plano| plano['name'] == 'Completo' }['coverages_selected']
    _selecao, ajustes = Autonomia::Agents::Tools::Native::SeguroAuto::CoberturasPedidas.aplicar(
      opcoes: cotacao['opcoes'], base: completo, pedidos: { 'carro_reserva' => '15', 'danos_materiais' => '100000' }
    )
    chaves_de(ajustes)
  end
  # O que não sai da cotação, escrito à mão com a origem: a proposta (`GerarPropostaSeguroAuto#resposta`, que precisa da
  # Justos para rodar), a `Falta` e as recusas em JSON (`instrucao`, `faltando`, `versoes`, `seguradoras`, `max_parcelas`)
  # e o `aviso` da simulação sem combinação (`SimularSeguroAuto#sem_combinacao`).
  let(:retorno_fora_da_cotacao) do
    %w[link_do_app plano nome parcelas total avisos instrucao faltando versoes seguradoras max_parcelas aviso]
  end
  # O que não é nome de campo: as chaves dos planos (dados de cada cotação), o campo `interacao` e o encerramento da
  # resposta do agente e o `#` de um título.
  let(:excecoes) { %w[roubo_e_furto terceiros completo personalizado ajuste_ interacao conversation_closed_for_now #] }

  def chaves_de(valor)
    case valor
    when Hash then valor.flat_map { |chave, dentro| [chave, *chaves_de(dentro)] }
    when Array then valor.flat_map { |item| chaves_de(item) }
    else []
    end
  end

  def entre_crases(texto)
    texto.split('`').each_slice(2).filter_map { |_fora, dentro| dentro&.split(':')&.first&.strip }.uniq
  end

  def nomes_dos_params(lista)
    lista.flat_map { |param| [param['name'], *Array(param['enum']).compact, *nomes_dos_params(Array(param['properties']))] }
  end

  it 'cada nome entre crases é parâmetro, retorno ou ferramenta real do Seguro Auto Justos, nunca código de recusa' do
    reais = nomes_dos_params(ferramentas.flat_map(&:params)) + retorno_da_cotacao + retorno_dos_ajustes + retorno_fora_da_cotacao +
            modelo[:ferramentas_nativas] +
            Autonomia::Agents::Tools::Native::GerarPropostaSeguroAuto::AVISOS +
            Autonomia::Agents::Tools::Native::SeguroAuto::RespostaDaCotacaoAuto::SITUACOES.values

    expect(ferramentas).to all(be_present)
    expect(entre_crases(texto) - reais - excecoes).to eq([])
  end

  it 'o retorno da cotação traz as chaves que a instrução cita' do
    expect(retorno_da_cotacao).to include('veiculo', 'planos', 'ajustes', 'plano_do_pdf', 'pdf_vai_junto', 'renovacao',
                                          'condutor_jovem_no_preco', 'ja_enviado', 'aviso_renovacao', 'proposta_do_carro',
                                          'situacao', 'aviso_plano', 'personalizado', 'plano', 'a_vista', 'parcelado',
                                          'parcela', 'total', 'coberturas')
  end

  it 'o ajuste traz as chaves que a instrução cita' do
    expect(retorno_dos_ajustes).to include('cobertura', 'pedido', 'usado', 'opcao_acima', 'motivo')
  end

  it 'os parâmetros da proposta que a instrução usa existem na ferramenta' do
    nomes = nomes_dos_params(Autonomia::Agents::Tools::Native::GerarPropostaSeguroAuto.params)

    expect(nomes).to include('plano', 'parcelas', 'email', 'telefone', 'inicio_vigencia', 'cliente_confirmou_resumo')
  end
end
