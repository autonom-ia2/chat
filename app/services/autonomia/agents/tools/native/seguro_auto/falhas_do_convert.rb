# AS FALHAS DO CONVERT QUE O CLIENTE RESOLVE, e o 2xx sem registro, no Seguro Auto Justos (#3273, T14 correção 3; fora
# da `FalhasDoAuto` só pelo tamanho). Medidas na Justos em 29/11, com a cotação e o PUT em 200:
#
# - 400 `cpf_does_not_match`: o e-mail já é de um usuário da Justos com outro CPF (casal ou família com o mesmo e-mail).
#   A proposta não saiu; o cliente dá outro e-mail, do próprio segurado, que passa pelo resumo e pelo "sim" de novo
#   (a Justos manda a proposta com os dados do segurado para ele). Sem nota. (O telefone pode ter regra igual na
#   Justos, mas não está provado: nada aqui supõe isso.)
# - 404 `vehicle_not_found`: o código FIPE e o ano da cotação não conferem com a placa. A causa provável é a versão
#   escolhida na lista; na primeira vez neste carro (`VersaoDoConvert`, decidido pela ferramenta) o cliente escolhe outra
#   e cota de novo. Sem nota. Da segunda vez, ou com uma versão só, segue `proposta_recusada` (`FalhasDoAuto`).
# - O 2xx com o banco falhando ao gravar a proposta: ela SAIU, só não ficou registrada aqui. Nota própria (a equipe pega
#   o link no portal), uma por cotação; nunca outro convert.
#
# O código vem do campo `error` do corpo (`Cliente::Erro#erro_da_seguradora`), nunca do texto; o `context` do corpo não
# é guardado. Nada aqui leva dado pessoal ao modelo, à nota ou ao log.
module Autonomia::Agents::Tools::Native::SeguroAuto::FalhasDoConvert
  NOTAS = Autonomia::Agents::Tools::Native::SeguroAuto::FalhasDoAuto::NOTAS
  VEICULO_NAO_CONFERE = 'vehicle_not_found'.freeze
  EMAIL_DE_OUTRO_CPF = 'cpf_does_not_match'.freeze

  TEXTO_VERSAO_NAO_CONFERE = 'A versão do carro escolhida não confere com a placa na Justos, e a proposta não saiu. Diga ' \
                             'ao cliente em uma frase que a versão não bateu com a placa. Chame `cotar_seguro_auto` com os ' \
                             'mesmos dados e `versao_fipe` null para receber a lista `versoes`, mostre a lista ao cliente e ' \
                             'cote de novo com o número que ele escolher em `versao_fipe` e `manter_plano` com a chave do ' \
                             'plano dele; depois, o resumo e a proposta de novo.'.freeze
  # O e-mail novo recebe da Justos a proposta com os dados do segurado: passa pelo resumo e pelo "sim" antes do convert.
  TEXTO_EMAIL_DE_OUTRO_CPF = 'O e-mail informado já está cadastrado na Justos com outro CPF, e a proposta não saiu. Peça ao ' \
                             'cliente outro e-mail, do próprio segurado. Mande o resumo da proposta de novo com o e-mail ' \
                             'novo e chame `gerar_proposta_seguro_auto` com ele em `email` só depois do "sim" do cliente.'.freeze
  TEXTO_PROPOSTA_SEM_REGISTRO = 'A Justos aceitou a proposta, mas o registro dela aqui falhou. Não chame de novo. Diga ao ' \
                                'cliente em uma frase que a proposta saiu e que a equipe vai mandar o link para pagar, e ' \
                                'passe a conversa para a equipe. A nota para a equipe já foi deixada.'.freeze

  module_function

  # O e-mail recusado sai da ficha da cotação na `EnvioDaPropostaAuto`; aqui, só o registro e o texto.
  def email_de_outro_cpf(erro, acao:, agent:, conversation:)
    Autonomia::Agents::Tools::Recusa.registrar('email_de_outro_cpf', slug: acao, agente: agent, conversa: conversation&.id,
                                                                     detalhe: erro.status&.to_s)
    TEXTO_EMAIL_DE_OUTRO_CPF
  end

  # A cotação já foi marcada pela `VersaoDoConvert` (a próxima vez neste carro não troca).
  def versao_nao_confere(erro, acao:, agent:, conversation:)
    Autonomia::Agents::Tools::Recusa.registrar('versao_fipe_nao_confere', slug: acao, agente: agent, conversa: conversation&.id,
                                                                          detalhe: erro.status&.to_s)
    TEXTO_VERSAO_NAO_CONFERE
  end

  def proposta_sem_registro(acao:, agent:, conversation:, cotacao_id:)
    chave = ['justos', 'proposta_sem_registro', acao, conversation&.id, cotacao_id].compact.join(':')
    Autonomia::Insurance::NotaNaHora.postar(conversation, chave: chave) { I18n.t("#{NOTAS}.proposta_sem_registro") }
    Autonomia::Agents::Tools::Recusa.registrar('proposta_auto_sem_registro', slug: acao, agente: agent, conversa: conversation&.id)
    TEXTO_PROPOSTA_SEM_REGISTRO
  end
end
