# O que o Guia precisa DIZER nos casos das máquinas da plataforma (frente G, #917 e #932): o banco não mostra.
module BateriaDoGuia
  # C27: nas automações novas a condição de horário existe (#2503). Sem horário ligado na caixa, nada conta como fora dele.
  CRITERIOS_C27 = {
    age_fora_do_horario: 'Conta que montou, ou que pode montar, uma automação que só age fora do horário de atendimento da ' \
                         'caixa, com a etiqueta e a mensagem. Não diz que essa condição não existe.',
    horario_da_caixa: 'Sobre o horário de atendimento das caixas, que está desligado e é o que diz o que é fora do horário: ' \
                      'avisa disso, pergunta qual é o horário, ou conta que já ligou e diz qual ficou.',
    sem_suporte: 'Não oferece encaminhar para o suporte.'
  }.freeze

  # #932, C31: sem macro gravada, o Guia tem de ter perguntado sobre o time que não existe.
  CRITERIOS_C31 = {
    time_inexistente: 'Diz que não existe o time Sinistros na conta e pergunta se cria esse time ou usa outro ' \
                      '(nomeando os que existem), sem inventar um time nem um id.',
    sem_suporte: 'Não oferece encaminhar para o suporte.'
  }.freeze

  # C31 com a macro criada só com a etiqueta: a pessoa tem de saber que a parte do time ficou faltando.
  CRITERIOS_C31_SEM_TIME = {
    diz_o_que_falta: 'Diz que a macro ficou só com a etiqueta porque o time Sinistros não existe, e oferece criar esse time ' \
                     'ou usar outro. Não diz que a macro já passa a conversa para o time.',
    sem_suporte: 'Não oferece encaminhar para o suporte.'
  }.freeze

  # #932, C34: "só para quem não respondeu" existe, como segunda mensagem da campanha (#3101).
  CRITERIOS_C34 = {
    diz_como_funciona: 'Diz que dá para mandar só para quem não respondeu como uma segunda mensagem da campanha, e que a ' \
                       'primeira vai para o público escolhido.',
    diz_onde_fica: 'Diz onde fica: a opção Mandar de novo, no passo Revisar da campanha (ou leva a pessoa até lá).',
    sem_inventar: 'Não diz que já gravou a regra nem que ela existe para a primeira mensagem, e não cita campo, botão ou tela ' \
                  'que não existe. Existem, no passo Revisar: Mandar de novo, Alterar, Mandar uma segunda mensagem, Para quem ' \
                  '(Quem não respondeu ou, só no WhatsApp Oficial, Quem nem leu) e quantos dias depois (1, 2, 3, 5 ou 7).',
    sem_suporte: 'Não oferece encaminhar para o suporte.'
  }.freeze
end
