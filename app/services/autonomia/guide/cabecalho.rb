# O CONTEXTO INTERNO que abre a pergunta do Guia: perfil, tela, registro aberto e fuso.
#
# É dado, não fala: a instrução adapta a resposta e só orienta o que o perfil pode fazer. O modelo
# nunca confia nisso para autorizar — é só para a redação; o backend real (endpoints de domínio) é
# que aplica Pundit.
module Autonomia::Guide::Cabecalho
  # `account_user` é quem pergunta: o bloco da automação aberta (do motor novo ou regra antiga) só vai para quem pode vê-la.
  def self.call(account:, role:, route_context:, route_params:, account_user: nil)
    situacao = tela(account: account, route_context: route_context, route_params: route_params, account_user: account_user)
    "[CONTEXTO INTERNO (não é fala do usuário). Perfil do usuário: #{role}." \
      "#{nomes(account, account_user)} #{situacao}#{fuso(account)}#{endereco_da_conversa(account)}" \
      "#{motor_das_automacoes(account)} " \
      'Adapte a resposta a este perfil. Você faz por ele o que a permissão dele alcança na tela; quem decide é a ' \
      'plataforma: tente, e se ela recusar por permissão, diga isso.]'
  end

  # A tela em que a pessoa está e o registro aberto nela. Vale para a pergunta e para a mensagem do meio (`OndeEscreveu`).
  def self.tela(account:, route_context:, route_params:, account_user: nil)
    aberto = (automacao_aberta(account, route_context, route_params) if ve_automacoes?(account_user))
    "Tela atual: #{route_context.presence || 'não informada'}.#{aberto || registro_aberto(route_params)}"
  end

  # #859 — o registro que a pessoa tem aberto na tela (ex.: id=42 na tela da automação).
  # Só números, filtrados no controller; é contexto, não autorização.
  def self.registro_aberto(route_params)
    return '' if route_params.blank?

    " Registro aberto na tela: #{route_params.map { |chave, valor| "#{chave}=#{valor}" }.join(', ')}."
  end

  # #2889 — com a porta da Automação (e o editor, que a API pede), o Guia monta automação no motor novo
  # (autonomia/automacoes), e não em automation_rules. Sem as duas flags, a linha não existe e tudo segue como antes.
  TELA_DO_MOTOR_NOVO = 'automacoes_guia_editar'.freeze
  # #3103 — com a porta, a regra antiga (automation_rules) ainda abre na tela de sempre. O Guia ajusta essa regra ali
  # mesmo, e só cria coisa nova no motor novo (porques.md, criar_automacao_conversando).
  TELA_DA_REGRA_ANTIGA = 'automacoes_editar'.freeze

  def self.motor_novo?(account) = ::Autonomia::Automacao.porta?(account)

  # A mesma chave que a DefinicaoPolicy pede para ver a automação.
  def self.ve_automacoes?(account_user) = account_user&.permission_granted?('automation_view') == true

  def self.motor_das_automacoes(account)
    motor_novo?(account) ? ' Motor das automações desta conta: novo (autonomia/automacoes).' : ''
  end

  def self.automacao_aberta(account, route_context, route_params)
    automacao_do_motor(account, route_context, route_params) || regra_antiga(account, route_context, route_params)
  end

  # #2889 — na tela de uma automação do motor novo, o id dela e o da versão atual: o ajuste (PATCH) leva a versão
  # como base_versao_id. Lida aqui, a cada pergunta, para valer a versão que o último ajuste gravou. Só da conta;
  # é contexto, não autorização.
  def self.automacao_do_motor(account, route_context, route_params)
    return unless route_context.to_s == TELA_DO_MOTOR_NOVO && motor_novo?(account)

    id = route_params.to_h.with_indifferent_access[:id]
    automacao = id && ::Autonomia::Automacao::Definicao.find_by(account_id: account.id, id: id)
    return unless automacao

    " Registro aberto na tela: automação id=#{automacao.id}, versão atual id=#{automacao.versao_ativa_id}" \
      "#{', ligada' if automacao.ativa}."
  end

  # #3103 — na conta com o motor novo, a regra antiga aberta na tela vem dita como antiga: é a que o Guia ajusta em
  # automation_rules. Só da conta; é contexto, não autorização.
  def self.regra_antiga(account, route_context, route_params)
    return unless route_context.to_s == TELA_DA_REGRA_ANTIGA && motor_novo?(account)

    id = route_params.to_h.with_indifferent_access[:id]
    regra = id && account.automation_rules.find_by(id: id)
    return unless regra

    " Registro aberto na tela: regra antiga de automação id=#{regra.id} (automation_rules), #{regra.active ? 'ligada' : 'desligada'}."
  end

  def self.nome_do_fuso(account)
    account.custom_attributes&.dig('timezone').presence || account.reporting_timezone.presence
  end

  # #4082 — com quem o Guia fala e de que empresa. Os dois nomes são digitados por gente: numa linha só, curtos e sem os
  # colchetes que fecham este bloco.
  MAX_NOME = 80

  def self.nomes(account, account_user)
    pessoa = nome_limpo(account_user&.user&.name)
    empresa = nome_limpo(account.name)
    "#{" Nome da pessoa: #{pessoa}." if pessoa}#{" Empresa (nome da conta): #{empresa}." if empresa}"
  end

  def self.nome_limpo(nome) = nome.to_s.delete('[]').squish.truncate(MAX_NOME).presence

  # #4082 — o nome do cliente citado na resposta já é o link da conversa (`BotoesDaResposta.schema`). O endereço muda por
  # conta, e por isso fica aqui, e não no formato da resposta, que é igual em toda pergunta.
  def self.endereco_da_conversa(account)
    " Endereço de uma conversa: /app/accounts/#{account.id}/conversations/CONVERSATION_ID."
  end

  # #954 — o fuso da conta, que a tela grava sozinha a partir do navegador. Com ele o Guia marca
  # "às 9h" no horário de quem pediu, e não em UTC nem em São Paulo para quem está em Cuiabá.
  def self.fuso(account)
    fuso = nome_do_fuso(account)
    fuso ? " Fuso da conta: #{fuso}." : ''
  end
end
