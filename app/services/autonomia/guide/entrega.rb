# Leva o aviso do Guia a quem deve recebê-lo (#935).
#
# - Só administradores (ou os da `para_quem` da vigia que forem administradores; se nenhum for, o dono). Agente comum: nada.
# - Um aviso por pessoa por pulso, juntando tudo o que cruzou: dez vigias juntas são um aviso só.
# - A `chave` é única: o mesmo aviso nunca nasce duas vezes.
# - Orçamento: 3 avisos por pessoa por dia. O excedente fica `adiado` e sai num resumo no dia seguinte.
#   O urgente não espera: conexão caída não pode esperar o dia seguinte (D5).
# - O aviso vira um turno da conversa da pessoa com o Guia, e a tela recebe pelo ActionCable.
# - O urgente também vira notificação (`guide_alert`): sino, push e e-mail que já existem.
class Autonomia::Guide::Entrega
  ORCAMENTO_DIARIO = 3
  # O resumo do dia é como o que o orçamento segurou chega: ele não conta no orçamento, senão ficaria adiado também e os
  # avisos que ele resume se perderiam (#3793).
  RESUMO = 'resumo:'.freeze
  # A vigia que mudou de dono ou foi desligada também não espera: o resumo só leva a primeira linha de cada aviso, e a
  # pessoa seguiria contando com uma vigia desligada (#4081). Sai uma vez por troca.
  PASSOU = 'passou:'.freeze
  EVENTO = 'guide.aviso.created'.freeze
  AVISO = Autonomia::Guide::Aviso

  def initialize(account, agora: Time.current)
    @account = account
    @agora = agora
    @texto = Autonomia::Guide::TextoDoAviso.new(account)
  end

  # `sinais`: [{ vigia:, valor:, media:, item_id: }] — o que cruzou o gatilho neste pulso.
  def avisar!(sinais, veredito)
    por_pessoa(sinais).each do |user, deles|
      chave = "pulso:#{user.id}:#{Digest::SHA256.hexdigest(deles.map { |sinal| marca(sinal) }.sort.join(','))}"
      entregar(user, chave: chave, gravidade: veredito.gravidade, sinal: { 'sinais' => deles.map { |sinal| sinal_de(sinal) } },
                     texto: @texto.do_pulso(deles, mesmo_assunto: veredito.mesmo_assunto))
    end
  end

  # As vigias de quem deixou de ser administrador passaram para `user` (`ficam`) ou foram desligadas (`saem`): um aviso só
  # (#4081). A `chave` leva o `updated_at` de cada uma, que muda na troca de dono: a mesma troca avisa uma vez, e uma troca
  # futura avisa de novo.
  def passou!(user, ficam, saem)
    vigias = ficam + saem
    marca = Digest::SHA256.hexdigest(vigias.map { |vigia| "#{vigia.id}@#{vigia.updated_at.to_f}" }.sort.join(','))
    entregar(user, chave: "#{PASSOU}#{user.id}:#{marca}", gravidade: 'agir', sinal: { 'vigias' => vigias.map(&:id) },
                   texto: @texto.passou(ficam, saem))
  end

  # A caixa do Facebook, do Instagram ou do TikTok perdeu a conexão (#4130): urgente. `vigia` é a "Conexão caída":
  # diz a quem vai (sem nenhum administrador nela, vão todos), e o número dela no sinal é o que o Guia desliga quando a pessoa
  # pede. A falha com uma pessoa não tira o aviso das outras. A `chave` leva o instante da queda: a nova tentativa só completa o
  # que faltou a cada um. Devolve true quando todos já têm o deles.
  def canal_caiu!(inbox, canal, vigia, caiu_em)
    texto = @texto.canal_caiu(inbox, canal)
    entregues = (administradores.where(id: vigia.para_quem).presence || administradores).map do |user|
      completar(user, chave: "canal_caiu:#{user.id}:#{inbox.id}:#{caiu_em}", gravidade: AVISO::URGENTE,
                      sinal: { 'inbox_id' => inbox.id, 'vigia_id' => vigia.id }, texto: texto)
    rescue StandardError => e
      Rails.logger.error("[autonomia][guide][entrega] canal_caiu inbox=#{inbox.id} user=#{user.id}: #{e.class}")
      false
    end
    entregues.any? && entregues.all?
  end

  # O WhatsApp API (sessão auxiliar do WhatsApp Híbrido, chat#1067) caiu, para todos os administradores.
  # `chave` leva o instante da queda: uma queda é um aviso só, mesmo com vários eventos do motor.
  # `parou` (#4130): `respostas`, `ligacoes` e `leitura`, juntos por `_e_`, ou `sem_oficial`. Sem ligação perdida, não chama
  # ninguém: a caixa segue atendendo pelo oficial.
  def whatsapp_api_caiu!(inbox, caiu_em, parou)
    gravidade = parou == 'sem_oficial' || parou.include?('ligacoes') ? AVISO::URGENTE : 'agir'
    administradores.find_each do |user|
      entregar(user, chave: "whatsapp_api:#{user.id}:#{inbox.id}:#{caiu_em.to_i}", gravidade: gravidade,
                     sinal: { 'inbox_id' => inbox.id }, texto: @texto.whatsapp_api_caiu(inbox, parou))
    end
  end

  # A caixa do WhatsApp oficial perdeu o acesso à conta da Meta (#2907): urgente, para todos os administradores.
  # `chave` leva o instante da queda: uma queda é um aviso só.
  def whatsapp_oficial_sem_acesso!(inbox, caiu_em)
    administradores.find_each do |user|
      entregar(user, chave: "whatsapp_oficial_sem_acesso:#{user.id}:#{inbox.id}:#{caiu_em.to_i}", gravidade: AVISO::URGENTE,
                     sinal: { 'inbox_id' => inbox.id }, texto: @texto.whatsapp_oficial_sem_acesso(inbox))
    end
  end

  # D11 (#3793): o segredo da chave da Microsoft que conecta os e-mails da conta vence logo. 30 dias antes avisa; 7 dias
  # antes é urgente (sino e push). A `chave` leva a data e o marco: cada marco sai uma vez por segredo, e um segredo
  # novo (outra data) volta a avisar. Vai a quem pode trocar a chave: o administrador e a função com integration_manage.
  def segredo_do_email_vencendo!(app, vence_em, marco)
    dias = (vence_em - @agora.to_date).to_i
    texto = @texto.segredo_do_email_vencendo(vence_em, dias, estimado: app.segredo_vence_estimado?)
    quem_cuida_das_integracoes.each do |user|
      entregar(user, chave: "segredo_do_email:#{user.id}:#{app.id}:#{vence_em.iso8601}:#{marco}",
                     gravidade: marco <= 7 ? AVISO::URGENTE : 'agir', sinal: { 'email_oauth_app_id' => app.id }, texto: texto)
    end
  end

  # #3793 PR 7 (D4): a caixa de e-mail parou e não volta sozinha. Urgente (conversa do Guia, sino e push) para quem pode
  # resolver: o administrador e a função com integration_manage que abre a tela do canal (#quem_resolve_a_caixa). Uma vez por queda: só chega
  # aqui quando a caixa acabou de ser marcada (Channel::Email#prompt_reauthorization!), e a `chave` leva o instante. A falha
  # com uma pessoa não tira o aviso das outras.
  def email_parado!(inbox, motivo)
    texto = @texto.email_parado(inbox, motivo)
    quem_resolve_a_caixa.each do |user|
      entregar(user, chave: "email_parado:#{user.id}:#{inbox.id}:#{@agora.to_i}", gravidade: AVISO::URGENTE,
                     sinal: { 'inbox_id' => inbox.id }, texto: texto)
    rescue StandardError => e
      Rails.logger.error("[EMAIL] aviso da queda falhou user_id=#{user.id} inbox_id=#{inbox.id}: #{e.class}")
    end
  end

  # O WhatsApp avisou que o número está perto (ou no) limite de conversas novas (chat#1067).
  # Uma vez por estado e ciclo; urgente só no bloqueio.
  def whatsapp_api_limite!(inbox, estado, inicio_ciclo, fim_ciclo)
    gravidade = estado == 'CAPPED' ? AVISO::URGENTE : 'agir'
    administradores.find_each do |user|
      entregar(user, chave: "whatsapp_api_limite:#{user.id}:#{inbox.id}:#{estado}:#{inicio_ciclo}", gravidade: gravidade,
                     sinal: { 'inbox_id' => inbox.id }, texto: @texto.whatsapp_api_limite(inbox, estado, fim_ciclo))
    end
  end

  # Alerta operacional do proxy do WhatsApp não oficial (#1516) para os administradores da conta da PLATAFORMA
  # (WHATSAPP_PROXY_ALERT_ACCOUNT_ID). `detalhes` já vem higienizado (nº de caixa/conta, plano, IP mascarado).
  # Um por código e assunto por hora: a chave leva a hora.
  def whatsapp_proxy!(codigo, detalhes, urgente:)
    marca = Digest::SHA256.hexdigest(detalhes.to_json).first(16)
    hora = @agora.beginning_of_hour.to_i
    administradores.find_each do |user|
      entregar(user, chave: "whatsapp_proxy:#{user.id}:#{codigo}:#{marca}:#{hora}", gravidade: urgente ? AVISO::URGENTE : 'agir',
                     sinal: detalhes.slice(:caixa, :conta).transform_keys(&:to_s).select { |_chave, valor| valor.is_a?(Numeric) },
                     texto: @texto.whatsapp_proxy(codigo, detalhes))
    end
  end

  # O gasto de `pessoa` com o Guia fugiu do normal dela (`GastoForaDoNormal`, #4085). A `chave` leva a conta e o dia: um aviso
  # por pessoa por dia, em cada conta. `quando`: `:hoje` ou `:ontem`. Vai a quem vê os custos da conta: o administrador e a
  # função com financial_view, como na Gestão de IA.
  def gasto_fora_do_normal!(pessoa, quando, dia, gasto:, normal:)
    quem_tem('financial_view').each do |user|
      entregar(user, chave: "gasto:#{@account.id}:#{user.id}:#{pessoa.id}:#{dia.iso8601}", gravidade: 'agir',
                     sinal: { 'user_id' => pessoa.id, 'valor' => gasto.round(6), 'media' => normal&.round(6) },
                     texto: @texto.gasto_fora_do_normal((pessoa.name unless pessoa == user), quando, dia, gasto: gasto, normal: normal))
    end
  end

  # O resumo dos adiados de dias anteriores: um por pessoa em cada conta, na primeira passada do dia.
  def resumir_adiados!
    adiados = AVISO.where(account: @account, estado: AVISO::ADIADO).where(created_at: ...@agora.beginning_of_day).includes(:user)
    adiados.group_by(&:user).each do |user, lista|
      aviso = entregar(user, chave: "#{RESUMO}#{@account.id}:#{user.id}:#{@agora.to_date.iso8601}", gravidade: 'info',
                             sinal: { 'avisos' => lista.map(&:id) }, texto: @texto.resumo(lista))
      AVISO.where(id: lista.map(&:id)).update_all(estado: AVISO::RESUMIDO, updated_at: @agora) if aviso # rubocop:disable Rails/SkipsModelValidations
    end
  end

  private

  def administradores
    @account.administrators
  end

  # A função personalizada (custom_role) só existe no Enterprise: carregada junto, sem uma consulta por pessoa.
  # #3794 — o aviso da caixa parada leva à tela do canal, que pede inbox_view (ou inbox_manage). Quem tem só
  # integration_manage não abre a tela: o aviso seria um beco sem saída, e o administrador já o recebe.
  def quem_resolve_a_caixa
    junto = AccountUser.reflect_on_association(:custom_role) ? %i[user custom_role] : %i[user]
    @account.account_users.includes(*junto).select do |account_user|
      account_user.permission_granted?('integration_manage') &&
        (account_user.permission_granted?('inbox_view') || account_user.permission_granted?('inbox_manage'))
    end.map(&:user)
  end

  def quem_cuida_das_integracoes = quem_tem('integration_manage')

  def quem_tem(permissao)
    junto = AccountUser.reflect_on_association(:custom_role) ? %i[user custom_role] : %i[user]
    @account.account_users.includes(*junto).select { |account_user| account_user.permission_granted?(permissao) }.map(&:user)
  end

  def por_pessoa(sinais)
    admins = administradores.to_a
    sinais.each_with_object(Hash.new { |hash, chave| hash[chave] = [] }) do |sinal, grupos|
      recebem = sinal[:vigia].quem_recebe(admins.map(&:id))
      admins.each { |user| grupos[user] << sinal if recebem.include?(user.id) }
    end
  end

  def marca(sinal)
    "#{sinal[:vigia].id}@#{sinal[:vigia].janela(@agora)}"
  end

  def sinal_de(sinal)
    { 'vigia_id' => sinal[:vigia].id, 'valor' => sinal[:valor], 'media' => sinal[:media], 'item_id' => sinal[:item_id] }.compact
  end

  # Entrega, ou termina a entrega que parou no meio: o aviso já gravado não se repete, só ganha o que faltou (#4130).
  def completar(user, chave:, **dados)
    aviso = AVISO.find_by(chave: chave)
    return entregar(user, chave: chave, **dados).present? if aviso.nil?

    na_conversa!(aviso) if aviso.turno.nil?
    notificar!(aviso) if aviso.notifications.none?
    true
  end

  # nil quando o aviso já existia (a chave é única).
  def entregar(user, chave:, gravidade:, sinal:, texto:)
    urgente = gravidade == AVISO::URGENTE
    no_orcamento = !urgente && !chave.start_with?(RESUMO, PASSOU)
    estado = no_orcamento && entregues_hoje(user) >= ORCAMENTO_DIARIO ? AVISO::ADIADO : AVISO::NOVO
    aviso = AVISO.create!(account: @account, user: user, chave: chave, estado: estado, gravidade: gravidade, sinal: sinal,
                          texto: texto, created_at: @agora)
    return aviso if aviso.estado == AVISO::ADIADO

    na_conversa!(aviso)
    notificar!(aviso) if urgente
    aviso
  rescue ActiveRecord::RecordNotUnique, ActiveRecord::RecordInvalid => e
    Rails.logger.info("[autonomia][guide][entrega] account=#{@account.id} user=#{user.id} repetido #{e.class}")
    nil
  end

  def entregues_hoje(user)
    AVISO.where(account: @account, user: user, created_at: @agora.all_day).where.not(turno_id: nil)
         .where.not('chave LIKE ?', "#{RESUMO}%").count
  end

  # O aviso entra na conversa mais recente da pessoa com o Guia; sem nenhuma, abre uma. O turno só fica gravado se o aviso
  # souber dele: solto, a nova tentativa (`completar`) punha outro igual na conversa.
  def na_conversa!(aviso)
    conversa = Autonomia::Guide::Conversa.de(@account, aviso.user).recentes.first ||
               Autonomia::Guide::Conversa.create!(account: @account, user: aviso.user,
                                                  titulo: Autonomia::Guide::Conversa.titulo_para(titulo_de(aviso)))
    aviso.transaction { aviso.update!(turno: Autonomia::Guide::Turno.do_aviso(conversa, aviso)) }
    ActionCableBroadcastJob.perform_later([aviso.user.pubsub_token], EVENTO,
                                          { account_id: @account.id, id: aviso.id, gravidade: aviso.gravidade })
  end

  # O título fica na lista de conversas: o do aviso com o custo da conta é a pergunta dele, sem o valor (#4085).
  def titulo_de(aviso)
    Autonomia::Guide::AcessoDoTurno.marca_do_aviso(aviso).empty? ? aviso.texto : aviso.texto.lines.last
  end

  def notificar!(aviso)
    Notification.create!(notification_type: :guide_alert, user: aviso.user, account: @account, primary_actor: aviso)
  end
end
