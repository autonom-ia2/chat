require 'rails_helper'

# #3967: a instrução e a voz do Seguro Garantia Akad, renderizadas como o turno as lê. Cada nome entre crases da instrução é um
# nome real que o modelo vê: um parâmetro (ou valor de enum) das ferramentas, uma chave do retorno delas ou do contexto do
# turno, ou o nome de uma ferramenta. Sem regex: o texto é cortado nas crases.
RSpec.describe Autonomia::Agents::Contratados::Instrucao do
  let(:modelo) { Autonomia::Agents::Contratados::MODELOS.fetch('seguro_garantia_akad') }
  let(:marca) do
    { 'modelo' => 'seguro_garantia_akad', 'nome_agente' => 'Lara', 'nome_corretora' => 'Corretora Exemplo',
      'sobre_corretora' => 'Corretora de seguros desde 2010.' }
  end
  let(:texto) { described_class.renderizar(agente(marca), hoje: Date.new(2026, 12, 16)) }
  let(:voz) { described_class.da_voz(agente(marca), hoje: Date.new(2026, 12, 16)) }
  let(:ferramentas) do
    modelo[:ferramentas_nativas].map { |slug| Autonomia::Agents::Tools::Registry.all.find { |ferramenta| ferramenta.slug == slug } }
  end
  # O retorno das ferramentas e o contexto do turno, com a origem: `Edital::Conferencia`, `Edital::Prazo`, `CotarSeguroGarantia#entrega` e
  # `#avisos`, `ResumoDaGarantia` (com `emissao_com_a_equipe`), `ConferirEmpresaGarantia`, `EmitirSeguroGarantia#emitida`, `CotacaoNoTurno#situacao`
  # e `MontarCasoGarantia` (#3991).
  let(:retornos) do
    %w[conferido observacao exigida lotes aceita_seguro tipo contratada garantia_ate conta_do_prazo falta_para_a_data_final atencao trecho
       uma_por_contratante entregar proposta_baixa
       numero_da_minuta pdf_vai_junto ja_enviado emissao prazo_minimo_de_90_dias valor_cabe peca faltando pode_cotar em_analise
       precisa_da_equipe em_conferencia emitida ja_estava_emitida primeiro_vencimento vencida apolice_na_conversa boletos_na_conversa
       equipe_vai_mandar para prazo quem_pede outros_contratantes emissao_com_a_equipe prazos_do_contrato se_ganhar_pede_outra_garantia
       assinar_o_contrato pronto o_que_fazer]
  end

  def agente(marca)
    Autonomia::Agents::Agent.new(account: build_stubbed(:account), config: { 'contratado' => marca })
  end

  def entre_crases(texto)
    texto.split('`').each_slice(2).filter_map { |_fora, dentro| dentro&.split(':')&.first&.strip }.uniq
  end

  it 'cada nome entre crases existe numa ferramenta, no retorno dela ou no contexto do turno' do
    parametros = ferramentas.flat_map(&:params).flat_map { |param| [param['name'], *Array(param['enum'])] }
    prontas = modelo[:prontas].map { |fonte| Autonomia::FerramentasProntas::Catalogo.buscar(fonte).slug }

    expect(entre_crases(texto) - parametros - retornos - modelo[:ferramentas_nativas] - prontas - %w[pronta_]).to eq([])
    expect(entre_crases(texto)).to include(*modelo[:ferramentas_nativas], *prontas)
  end

  it 'nome do agente, da corretora e o que ela conta sobre si entram nos dois textos, sem marcador sobrando', :aggregate_failures do
    [texto, voz].each do |escrito|
      expect(escrito).to include('Você é Lara, da Corretora Exemplo, corretora de seguros.', 'Corretora de seguros desde 2010.')
      described_class::VARIAVEIS.each_key { |marcador| expect(escrito).not_to include(marcador) }
    end
  end

  it 'com os maiores valores da marca, cabe na coluna da instrução' do
    grande = marca.merge('nome_agente' => 'a' * described_class::MAX_NOME, 'nome_corretora' => 'b' * described_class::MAX_NOME,
                         'sobre_corretora' => 'c' * described_class::MAX_SOBRE)

    expect(described_class.renderizar(agente(grande)).length).to be <= Autonomia::Agents::Agent::MAX_INSTRUCTION_LENGTH
  end

  it 'só emite com o sim ao resumo, nunca repete a emissão incerta e não diz que mandou a apólice', :aggregate_failures do
    expect(texto).to include('Só um "sim" escrito ou falado a esse resumo emite', '`resumo_confirmado: true`',
                             'Não chame de novo, não diga que saiu nem que falhou', 'nunca diga que já mandou')
    expect(voz).to include('**Só um sim claro a essa pergunta vale.**', 'não diga que já foram nem prometa prazo')
  end

  # #3991: o que as conversas reais ensinaram, nos dois textos.
  it 'pergunta o momento junto com o prazo de entrega, avisa da segunda garantia e responde o que não é seguro garantia', :aggregate_failures do
    expect(texto).to include('até quando ele precisa entregar a garantia', '`se_ganhar_pede_outra_garantia`', 'CNPJ trocado',
                             'Contrato que já começou há meses', 'aqui o seguro garantia é só para empresa', 'a fiança locatícia',
                             '"garantia de pagamento"')
    expect(voz).to include('e até quando precisa entregar?', 'ganhando, o contrato pede outra garantia, maior', 'parece trocado',
                           'aqui é só para empresa')
  end

  # #4061
  it 'num processo, pede o número inteiro e a vara, e deixa a segunda garantia com a equipe', :aggregate_failures do
    expect(texto).to include('com os 20 dígitos', 'também a vara, com a cidade', '**Um processo, uma garantia.**',
                             'o número é o do processo administrativo do débito', 'a equipe acerta a vara antes de emitir')
    expect(voz).to include('o nome de quem recebe a garantia e a vara vão na apólice', 'no cível, o rascunho sai sem a vara')
  end

  # #3998: o contrato começado vai com o caso montado, a empresa do documento é confirmada antes de cotar, e depois de passar o agente
  # para de pedir dados.
  it 'monta o caso do contrato começado, confirma a empresa do documento e para depois de passar', :aggregate_failures do
    expect(texto).to include('o `caso` é `contrato_em_andamento`', '**O CNPJ veio do documento, não dele**', 'antes de conferir e cotar',
                             '**Depois de passar, pare.**', 'Nunca pergunte nada só para completar a passagem')
    expect(texto).not_to include('Não é caso de `montar_caso_garantia`: a leitura')
    expect(voz).to include('O CNPJ veio só do documento', 'o backend monta o caso para a equipe (seção 8)',
                           '**Depois de chamar a equipe, pare:**')
  end

  # #4015: a empresa de teste da Akad tem 11 dígitos, e quem decide se o número é de uma pessoa é a ferramenta, não o modelo.
  it 'manda à conferência o número com 11 dígitos em vez de recusar sozinha', :aggregate_failures do
    expect(texto).to include('não o tamanho do número', 'mesmo com 11 dígitos ou com cara de CPF',
                             'Nunca recuse o número da empresa sem chamar a ferramenta', 'não passa por ela')
    expect(voz).to include('Ele disse onze números: delegue assim mesmo', 'não o tamanho do número')
    descricao = Autonomia::Agents::Tools::Native::ConferirEmpresaGarantia.params.first['description']
    expect(descricao).to include('mesmo com 11 dígitos', 'quem diz se é CPF de pessoa é esta ferramenta')
  end

  it 'limite e motivo da análise nunca são ditos', :aggregate_failures do
    expect(texto).to include('Nunca diga o número do limite', 'Nunca diga "negada", "recusada", "sem crédito" ou "sem limite"')
    expect(voz).to include('Nunca diga o número do limite', 'Nunca diga "negada", "recusada", "sem crédito" nem o motivo')
  end
end
