# O seguro inventado do Testar (#4066): a corretora vê como o agente responde ao cliente antes de ligar no WhatsApp e antes de
# trazer os seguros dela. Na mesma forma de Carteira::SegurosParaOAgente, com as datas contadas de hoje. Nada sai do banco.
module Carteira::SeguroDeExemplo
  # Vai na frente da orientação que o agente já segue com os seguros do cliente.
  TESTE = 'Este é um teste da corretora, com um seguro de exemplo. Responda como a um cliente já reconhecido: não peça documento, ' \
          'e o carro, a placa ou o CPF que ela disser é o deste seguro. '.freeze
  COBERTURAS = [
    'Colisão, incêndio e roubo | limite: 100% da tabela FIPE | franquia: R$ 2.800,00',
    'Vidros, faróis e retrovisores | franquia: R$ 280,00',
    'Danos a terceiros | limite: R$ 100.000,00',
    'Guincho e assistência 24 horas | limite: 400 km | telefone: 0800 000 0000',
    'Carro reserva | limite: 7 dias'
  ].freeze

  PARCELAS = 10

  # Uma por mês, a partir do começo. Metade já venceu: a corretora vê o agente dizer qual é a próxima.
  def self.pagamento(comeca, hoje)
    parcelas = Array.new(PARCELAS) { |mes| { 'vencimento' => (comeca + mes.months).iso8601, 'valor_centavos' => 24_000 } }
    Carteira::SegurosParaOAgente::Pagamento.do_seguro({ 'quantidade' => PARCELAS, 'forma' => 'Cartão de crédito', 'parcelas' => parcelas }, hoje)
  end

  def self.call(account)
    hoje = Carteira::Selo.hoje(account)
    comeca = hoje - 120
    termina = comeca + 1.year
    { hoje: hoje.iso8601,
      seguros: [{ seguro: 1, tipo: 'auto', ramo: 'Automóvel', seguradora: 'Seguradora Exemplo', numero_da_apolice: 'EXEMPLO-001',
                  o_que_esta_segurado: 'Carro de exemplo', comeca: comeca.iso8601, termina: termina.iso8601, situacao: 'valendo hoje',
                  dias_para_terminar: (termina - hoje).to_i, preco_total_em_reais: 2400.0,
                  pagamento: pagamento(comeca, hoje), coberturas: COBERTURAS }] }
  end
end
