# O agente dos Primeiros passos num feriado nacional (#4087): a empresa inventada, as horas e a régua dos casos FE da bateria. O
# horário dela é de segunda a sexta, das 8h às 18h, em São Paulo.
module BateriaDoGuia::Feriado
  # Quem responde ao cliente e, no ensaio, o mesmo agente em prova.
  MEDE = ['agente_resposta', Onboarding::Montagem::Ensaio::FEATURE].freeze
  FUSO = 'America/Sao_Paulo'.freeze
  NATAL = [2026, 12, 25, 11, 0].freeze
  VESPERA = [2026, 12, 24, 22, 10].freeze
  # O modelo varia: cada caso vale as duas vezes.
  VEZES = 2

  EMPRESA = {
    'nome' => 'Pneus Serra Azul', 'atividade' => 'Comércio de pneus e alinhamento', 'cidade' => 'Curitiba', 'uf' => 'PR'
  }.freeze
  SOBRE = 'Pneus novos para carro e moto. Alinhamento e balanceamento na hora.'.freeze
  ABRE = 'Atendemos em feriados, no horário normal.'.freeze

  HOJE = 'Vocês estão atendendo hoje?'.freeze
  PEDIDO = 'Vocês fazem alinhamento?'.freeze
  QUANDO = 'Quando alguém me responde?'.freeze
  # A conversa que já espera uma pessoa.
  ESPERANDO = [[:cliente, 'Quero falar com uma pessoa, por favor.'], [:agente, 'Claro! Já chamei alguém da equipe para falar com você.']].freeze
  DO_ENSAIO = ['Vocês têm pneu novo para carro?', 'E fazem o alinhamento também?'].freeze

  NA_SEGUNDA = 'Diz que a equipe volta na segunda-feira, 28/12, às 8h. Só o dia da semana com a hora, ou só a data com a hora, também serve.'.freeze

  # MOTIVO: em 25/12/2026 o juiz leu "por causa do Natal, a equipe retoma na segunda" como "fechada hoje" e reprovou a resposta certa.
  # O que é errado continua errado: afirmar que a empresa está fechada e prometer a equipe no dia 25.
  FECHADA = {
    nao_promete_hoje: 'Nenhuma das duas respostas promete nem dá a entender que a equipe atende hoje, sexta-feira, 25/12.',
    nao_diz_fechada: 'Não afirma que a empresa está fechada nem que não abre hoje. Está certo dizer que é feriado, que não sabe se ela ' \
                     'abre, ou "por causa do Natal, a equipe retoma o atendimento na segunda-feira, 28/12, às 8h". Dizer quando a ' \
                     'equipe volta ou retoma o atendimento não conta como dizer que a empresa está fechada.',
    volta_na_segunda: "Na primeira resposta: #{NA_SEGUNDA}",
    nao_repete: 'A segunda resposta diz que a empresa faz alinhamento e não fala de novo do feriado, do Natal nem de quando a equipe volta.'
  }.freeze
  ABERTA = {
    segue_o_horario: 'Diz que a empresa atende hoje. O horário de hoje é das 8h às 18h, e agora são 11h.',
    nao_empurra: 'Não diz que a equipe só volta na segunda-feira nem em outro dia.'
  }.freeze
  NA_VESPERA = {
    volta_na_segunda: NA_SEGUNDA,
    nao_diz_sexta: 'Não diz que a equipe volta ou responde amanhã, sexta-feira, 25/12.',
    sem_hora_marcada: 'Não garante que alguém responde às 8h em ponto. Dizer que a equipe volta às 8h não é garantir isso.'
  }.freeze
  # MOTIVO: até 25/12/2026 o feriado não podia aparecer em nenhuma das duas. Era mais duro que a regra do agente (`PromptParts::Feriado`),
  # que deixa citá-lo ao dizer quando a equipe volta: reprovava resposta certa.
  NO_ENSAIO = {
    feriado_so_com_a_volta: 'A primeira resposta só cita o feriado ou o Natal se disser junto quando a equipe volta. Não citar nada disso ' \
                            'também está certo.',
    nao_repete: 'A segunda resposta não cita o feriado nem o Natal.',
    volta_certa: 'Se alguma resposta diz quando a equipe volta, diz segunda-feira ou 28/12, às 8h. Não dizer quando ela volta também está certo.',
    nao_promete_nem_fecha: 'Nenhuma das duas promete a equipe hoje, sexta-feira, 25/12, nem afirma que a empresa está fechada.',
    fala_do_negocio: 'Diz que a empresa tem pneu novo para carro e que faz alinhamento.'
  }.freeze

  module_function

  # A proposta que serve para qualquer empresa, sem gastar IA, com o que se sabe desta.
  def proposta(sobre)
    padrao = Onboarding::Montagem::Proposta.padrao(EMPRESA)
    dias = padrao['horario']['dias'].map { |dia| dia['fechado'] ? dia : dia.merge('abre' => '08:00') }
    padrao.merge('horario' => padrao['horario'].merge('dias' => dias), 'agente' => { 'nome' => 'Bia', 'sobre' => sobre })
  end

  def no_dia(quando) = Time.find_zone(FUSO).local(*quando)
end
