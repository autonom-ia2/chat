# OS PARÂMETROS DE `cotar_seguro_garantia` (#3967), fora da ferramenta só pelo tamanho. Só a modalidade é obrigatória: o que o
# cliente não disse vai como null, e quem diz o que falta é o servidor (`PedidoDeGarantia`).
module Autonomia::Agents::Tools::Native::SeguroGarantia::ParametrosDaGarantia
  PedidoDeGarantia = Autonomia::Agents::Tools::Native::SeguroGarantia::PedidoDeGarantia

  def self.opcional(nome, tipo, descricao, **extra)
    { 'name' => nome, 'type' => tipo, 'required' => false, 'description' => descricao, **extra.transform_keys(&:to_s) }
  end

  LISTA = [
    { 'name' => 'modalidade', 'type' => 'string', 'required' => true, 'enum' => PedidoDeGarantia::MODALIDADES,
      'description' => 'licitante: para participar de uma licitação. executante: para assinar ou manter um contrato, com órgão ' \
                       'público ou com empresa. recursal: no lugar do depósito de um recurso trabalhista. adiantamento: para receber ' \
                       'adiantado parte do contrato. civel, trabalhista, execucao_fiscal, fiscal_antecipatoria: garantia num processo ' \
                       'na Justiça (cível; trabalhista fora do recurso; execução fiscal; ou para antecipar a garantia de um débito fiscal ' \
                       'antes da execução).' },
    opcional('cnpj_da_empresa', 'string', 'CNPJ da empresa que contrata a garantia, como o cliente mandou, mesmo com 11 dígitos: ' \
                                          'quem diz se é CPF de pessoa é a ferramenta.'),
    opcional('valor_da_garantia', 'number', 'Quanto a garantia precisa cobrir, em reais, como está no documento. No recursal e nos ' \
                                            'processos, o valor do depósito, da condenação ou do débito, sem o acréscimo (a ferramenta ' \
                                            'soma). No adiantamento, o valor adiantado.'),
    opcional('documento_de_quem_pede', 'string', 'CNPJ do órgão ou da empresa que exige a garantia, nunca o da contratada. No adiantamento, ' \
                                                 'quem paga adiantado. No recursal, no cível e no trabalhista, o CPF ou CNPJ da outra ' \
                                                 'parte do processo (quem moveu a ação ou cobra a dívida). Nas fiscais, o CNPJ do órgão ' \
                                                 'que cobra o tributo (a União, o estado ou o município).'),
    opcional('nome_de_quem_pede', 'string', 'Só quando a outra parte do processo é uma pessoa: o nome completo dela, exatamente como no ' \
                                            'processo.'),
    opcional('cep_de_quem_pede', 'string', 'Só quando a outra parte do processo é uma pessoa: o CEP dela, que está na petição inicial.'),
    opcional('numero_de_quem_pede', 'string', 'Só quando a outra parte do processo é uma pessoa: o número da casa dela; sem número, "SN".'),
    opcional('numero_do_documento', 'string', 'O número do edital, do contrato ou do processo. O do processo judicial, só ele e inteiro, com ' \
                                              'os 20 dígitos, sem a vara. Na fiscal antecipatória, o do processo administrativo do débito, ' \
                                              'só o número, que é o que a apólice cita; sem ele, o da ação que já existe.'),
    opcional('numero_anterior', 'string', 'No executante, no adiantamento e nos processos (menos o recursal), quando esta mesma garantia já ' \
                                          'foi cotada com outro número e agora saiu o definitivo (o do contrato, no lugar do da ' \
                                          'licitação; o do processo judicial, no lugar do administrativo): o número usado antes. ' \
                                          'Aquela minuta deixa de valer, e a emissão fica com a equipe. Senão, null.'),
    opcional('valor_do_documento', 'number', 'Licitação: o valor estimado no edital. Contrato e adiantamento: o valor do contrato.'),
    opcional('data_do_documento', 'string', 'AAAA-MM-DD. Licitação: a publicação do edital. Contrato: a data dele; ainda sem ' \
                                            'assinatura, a do ofício, da homologação ou, sem nenhuma, a do dia em que o contrato começa.'),
    opcional('objeto', 'string', 'O que está sendo contratado, como está no documento, com os outros números que identificam a ' \
                                 'contratação (contrato, licitação, processo, aditivo).'),
    opcional('tipo_de_contrato', 'string', 'Só no executante: o que a empresa vai fazer.', enum: PedidoDeGarantia::TIPOS_DE_CONTRATO),
    opcional('cobertura_trabalhista', 'boolean', 'Só no executante: true quando o documento ou o cliente diz que o contrato pede ' \
                                                 'cobertura de ações trabalhistas. O documento lido não fala dela: false. Sem documento e ' \
                                                 'ele não sabe: false, com cobertura_trabalhista em supostos.'),
    opcional('cobertura_de_multas', 'boolean', 'Só no executante: se o contrato pede que a garantia cubra multas. Não diz nada: null.'),
    opcional('exigencia_a_conferir', 'boolean', 'true quando a leitura trouxe em atencao uma exigência desta garantia, menos ' \
                                                'uma_por_contratante, ou quando a foto ou o cliente mostra uma: retomada, primeira ' \
                                                'demanda, nota da seguradora ou outra cláusula que a apólice comum pode não atender. A ' \
                                                'emissão fica com a equipe. Senão, null.'),
    opcional('inicio', 'string', 'AAAA-MM-DD. O dia em que a garantia começa a valer: o começo do contrato, quando o documento o traz. ' \
                                 'No recursal e nos processos, o dia em que a apólice vai ao processo; sem data dita, hoje.'),
    opcional('fim', 'string', 'AAAA-MM-DD. O último dia da garantia, com o tempo a mais que o documento pede depois do contrato (garantia_ate, ' \
                              'na leitura). No recursal e nos processos vai null: a ferramenta conta pelos anos.'),
    opcional('dias_depois_do_fim', 'integer', 'Só sem PDF lido, quando o cliente disse ou a foto mostra que a garantia vale alguns dias ' \
                                              'corridos a mais depois do contrato: quantos dias. Aí fim é o último dia do contrato, e a ' \
                                              'conta é da ferramenta. Em dias úteis, null: pergunte a data final da garantia. Com ' \
                                              'garantia_ate da leitura: null.'),
    opcional('supostos', 'array', 'Os campos que o cliente não soube dizer e você supôs pela 4.4 da instrução: ' \
                                  "#{PedidoDeGarantia::SUPOSICOES.join(', ')}; no recursal, também valor_da_garantia. Entra também a " \
                                  'data do documento ou o prazo que você escolheu porque ele não soube qual vale. O que ele disse não ' \
                                  'entra. Antes de emitir, cada um vira pergunta. Senão, null.',
             items: 'string'),
    opcional('recurso', 'string', 'Só no recursal: qual é o recurso.', enum: PedidoDeGarantia::RECURSOS),
    opcional('tribunal', 'string', 'Só no recursal, no cível, no trabalhista e na execução fiscal: o tribunal ou a vara, com a cidade e ' \
                                   'o estado.'),
    opcional('anos', 'integer', 'Quantos anos a garantia vale. Recursal e trabalhista: 3, 4 ou 5 (sem pedido, 3). Cível: 2 a 5 (sem ' \
                                'pedido, 2). Nas fiscais são sempre 5: null.'),
    opcional('acao', 'string', 'Só nos processos: o tipo da ação em que a garantia entra. Cível: cobranca, cumprimento_de_sentenca, ' \
                               'execucao, declaratoria, rescisoria, mandado_de_seguranca. Trabalhista: reclamacao_trabalhista, ' \
                               'cumprimento_de_sentenca. Execução fiscal: execucao_fiscal, anulatoria, mandado_de_seguranca, ' \
                               'declaratoria, rescisoria. Fiscal antecipatória: antecipacao_de_garantia, mandado_de_seguranca, ' \
                               'anulatoria, declaratoria.', enum: PedidoDeGarantia::ACOES),
    opcional('acrescimo', 'integer', 'Só nos processos: o acréscimo sobre o valor, de 0 a 30, quando a decisão ou o cliente diz outro. ' \
                                     'Sem isso, null: vale 30, o do art. 835 do CPC. Acima de 30, esta seguradora não faz: é com a ' \
                                     'equipe (montar_caso_garantia).'),
    opcional('cda', 'string', 'Nas fiscais: o número da certidão de dívida ativa (CDA); várias, separadas por vírgula. Na execução fiscal ' \
                              'é exigido; na antecipatória, vai se o débito já foi inscrito.'),
    opcional('tributo', 'string', 'Só nas fiscais: o tributo discutido (ICMS, IPI, IRPJ...).'),
    opcional('auto_de_infracao', 'string', 'Só na fiscal antecipatória, se houver: o número do auto de infração; vários, separados por vírgula.'),
    opcional('outra_garantia', 'string', 'Só quando há mais de uma garantia para este mesmo número: o que diferencia esta (lote 2, ' \
                                         'aditivo 1), igual em todas as cotações dela. Com uma só, null.')
  ].freeze
end
