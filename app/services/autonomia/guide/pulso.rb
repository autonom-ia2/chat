# O Guia olhando a conta sozinho, a cada 15 minutos (#935).
#
# Duas camadas, para o repouso custar zero:
# 1. mede as vigias da conta (no máximo 20) com a mesma leitura de `ler_da_conta`, como quem criou cada
#    uma. Se nada cruzou o gatilho, termina aqui: nenhuma chamada a modelo nenhum.
# 2. o que cruzou vai ao Jev numa ida só (`Triagem`) e vira aviso (`Entrega`).
#
# A mesma vigia avisa no máximo uma vez por janela (`ultima_janela`), e o que já avisou nesta janela
# nem chega ao Jev. Leitura que passa de 2 s é pulada neste pulso, com log: o pulso roda para muitas
# contas e não pode ficar preso numa. Um pulso por conta por vez (trava no Redis).
#
# A vigia padrão da conexão caída não é medida: o canal que caiu avisa na hora, com o nome da caixa (`ConexaoCaida`). O pulso só
# leva o aviso que não saiu na hora, porque a vigia estava silenciada ou desligada, ou porque a entrega falhou.
#
# Vigia de quem deixou de ser administrador passa aqui para outro administrador, que fica sabendo, e a leitura
# seguinte já sai com a permissão dele (#4081). Até lá ela não mede. Conta sem administrador nenhum não mede nada.
class Autonomia::Guide::Pulso
  LIMITE_DE_LEITURA = 2.0
  ATIVIDADE_DO_ADMIN = 7.days
  TRAVA = 10.minutes.to_i
  # `agora` só antecipa: vários ganchos no mesmo minuto viram um pulso.
  ANTECIPAR_NO_MAXIMO_A_CADA = 1.minute.to_i
  VIGIA = Autonomia::Guide::Vigia

  class << self
    # As contas que o pulso agendado mede: com vigia ligada e um administrador ativo nos últimos 7 dias.
    def contas
      com_vigia = VIGIA.medindo.distinct.pluck(:account_id)
      AccountUser.where(account_id: com_vigia, role: :administrator).where(active_at: ATIVIDADE_DO_ADMIN.ago..)
                 .distinct.pluck(:account_id)
    end

    # Um sinal empurrado (conexão caída, decisão em espera, saúde do WhatsApp): mede já, em vez de
    # esperar o próximo pulso. Nunca levanta: o gancho é de quem chamou.
    def agora(account)
      return if account.nil? || !VIGIA.da_conta(account).medindo.exists?
      return unless Redis::Alfred.set("autonomia:guide:pulso:agora:#{account.id}", 1, nx: true, ex: ANTECIPAR_NO_MAXIMO_A_CADA)

      Autonomia::Guide::PulsoJob.perform_later(account.id)
    rescue StandardError => e
      Rails.logger.warn("[autonomia][guide][pulso] agora account=#{account&.id} #{e.class}: #{e.message}")
    end
  end

  def initialize(account, agora: Time.current, relogio: -> { Process.clock_gettime(Process::CLOCK_MONOTONIC) })
    @account = account
    @agora = agora
    @relogio = relogio
  end

  def perform
    trava = SecureRandom.hex(8)
    return unless Redis::Alfred.set(chave_da_trava, trava, nx: true, ex: TRAVA)

    begin
      medir_e_avisar
    ensure
      Redis::Alfred.delete_if_equals(chave_da_trava, trava)
    end
  end

  private

  def medir_e_avisar
    entrega.resumir_adiados!
    return if administradores.empty?

    passar_orfas
    Autonomia::Guide::ConexaoCaida.avisar_as_que_faltam!(@account)
    sinais = medir
    return if sinais.empty?

    veredito = Autonomia::Guide::Triagem.new(account: @account).classificar(sinais)
    sinais.each { |sinal| sinal[:vigia].avisou!(@agora) }
    entrega.avisar!(sinais, veredito) if veredito.avisar
  end

  def entrega
    @entrega ||= Autonomia::Guide::Entrega.new(@account, agora: @agora)
  end

  def chave_da_trava
    "autonomia:guide:pulso:#{@account.id}"
  end

  # Quem usou o painel por último vem primeiro: é quem herda a vigia sem dono.
  def administradores
    @administradores ||= @account.account_users.administrator.order(Arel.sql('active_at DESC NULLS LAST'), :id).pluck(:user_id)
  end

  # A vigia de um item que o novo dono não abre é desligada: ligada, ela ficaria calada para sempre. Quando a leitura falha,
  # ainda não dá para saber: a troca fica para o próximo pulso, e só depois de um dia falhando ela é desligada.
  def passar_orfas
    orfas = VIGIA.da_conta(@account).medindo.order(:id).reject { |vigia| administradores.include?(vigia.criado_por_id) }
    orfas.group_by { |vigia| herdeiro(vigia) }.each do |user_id, vigias|
      user = User.find(user_id)
      acesso = vigias.group_by { |vigia| vigia.aberta_por(user) }
      desistir, esperar = acesso.fetch(:falhou, []).partition { |vigia| vigia.esperou_demais_por_dono?(@agora) }
      esperar.each { |vigia| vigia.esperar_dono!(@agora) }
      trocar_dono(user, acesso.fetch(:sim, []), acesso.fetch(:nao, []) + desistir)
    end
  end

  # Um aviso só, com todas as que ele recebeu. O aviso sai antes, e a troca é do grupo inteiro ou de nenhuma: se o pulso
  # cair no meio, o próximo acha o mesmo grupo, e a chave do aviso não o deixa repetir.
  def trocar_dono(user, ficam, saem)
    return if ficam.empty? && saem.empty?

    entrega.passou!(user, ficam, saem)
    VIGIA.transaction do
      ficam.each { |vigia| vigia.passar_para!(user.id, @agora) }
      saem.each { |vigia| vigia.desligar!(@agora) }
    end
  end

  # Quem já recebia os avisos dela e ainda é administrador; senão, o administrador que usou o painel por último.
  def herdeiro(vigia)
    (administradores & vigia.para_quem).first || administradores.first
  end

  # Só com a permissão de quem ainda é administrador: a que espera novo dono fica de fora.
  def medir
    vigias = VIGIA.da_conta(@account).medindo.where(criado_por_id: administradores).includes(:criado_por)
                  .order(:id).limit(VIGIA::TETO_POR_CONTA)
    vigias.reject(&:da_conexao?).filter_map { |vigia| medir_uma(vigia) }
  end

  # O sinal da vigia quando ela cruzou o gatilho e ainda não avisou nesta janela; senão nil.
  def medir_uma(vigia)
    resultado = ler(vigia)
    return if resultado.nil?

    media = vigia.media
    cruzou = vigia.cruzou?(resultado.valor, @agora)
    vigia.medir!(resultado.valor, @agora)
    return unless cruzou && vigia.ultima_janela != vigia.janela(@agora)

    { vigia: vigia, valor: resultado.valor, media: media, item_id: resultado.item_id }
  end

  def ler(vigia)
    resultado, duracao = cronometrar { vigia.medir_agora }
    return pulada(vigia, "lenta #{duracao.round(2)}s") if duracao > LIMITE_DE_LEITURA

    resultado
  rescue VIGIA::SemMedida => e
    pulada(vigia, e.message)
  end

  def cronometrar
    comeco = @relogio.call
    resultado = yield
    [resultado, @relogio.call - comeco]
  end

  def pulada(vigia, motivo)
    Rails.logger.info("[autonomia][guide][pulso] account=#{@account.id} vigia=#{vigia.id} pulada: #{motivo}")
    nil
  end
end
