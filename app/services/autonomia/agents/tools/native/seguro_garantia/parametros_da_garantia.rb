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
                       'público ou com empresa. recursal: no lugar do depósito de um recurso trabalhista.' },
    opcional('cnpj_da_empresa', 'string', 'CNPJ da empresa que contrata a garantia, como o cliente mandou, mesmo com 11 dígitos: ' \
                                          'quem diz se é CPF de pessoa é a ferramenta.'),
    opcional('valor_da_garantia', 'number', 'Quanto a garantia precisa cobrir, em reais, como está no documento. No recursal, o ' \
                                            'valor do depósito, sem os 30% (a ferramenta soma).'),
    opcional('documento_de_quem_pede', 'string', 'CNPJ do órgão ou da empresa que exige a garantia, nunca o da contratada. No recursal, ' \
                                                 'o CPF ou CNPJ de quem moveu a ação.'),
    opcional('nome_de_quem_pede', 'string', 'Só quando quem moveu a ação é uma pessoa: o nome completo dela.'),
    opcional('cep_de_quem_pede', 'string', 'Só quando quem moveu a ação é uma pessoa: o CEP dela, que está na petição inicial.'),
    opcional('numero_de_quem_pede', 'string', 'Só quando quem moveu a ação é uma pessoa: o número da casa dela; sem número, "SN".'),
    opcional('numero_do_documento', 'string', 'O número do edital, do contrato ou do processo.'),
    opcional('numero_anterior', 'string', 'Só no executante, quando esta mesma garantia já foi cotada com outro número (o da licitação ' \
                                          'ou do processo) e agora saiu o do contrato: o número usado antes. Aquela minuta deixa de ' \
                                          'valer, e a emissão fica com a equipe. Senão, null.'),
    opcional('valor_do_documento', 'number', 'Licitação: o valor estimado no edital. Contrato: o valor do contrato.'),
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
    opcional('inicio', 'string', 'AAAA-MM-DD. O dia em que a garantia começa a valer: o começo do contrato, quando o documento o traz.'),
    opcional('fim', 'string', 'AAAA-MM-DD. O último dia da garantia, com o tempo a mais que o documento pede depois do contrato (garantia_ate, ' \
                              'na leitura). No recursal vai null.'),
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
    opcional('tribunal', 'string', 'Só no recursal: o tribunal ou a vara, com a cidade e o estado.'),
    opcional('anos', 'integer', 'Só no recursal: 3, 4 ou 5 anos. Sem pedido do cliente, null (vale 3).'),
    opcional('outra_garantia', 'string', 'Só quando há mais de uma garantia para este mesmo número: o que diferencia esta (lote 2, ' \
                                         'aditivo 1), igual em todas as cotações dela. Com uma só, null.')
  ].freeze
end
