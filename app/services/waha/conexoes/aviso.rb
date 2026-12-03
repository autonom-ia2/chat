# O aviso de que o WhatsApp de uma caixa caiu (#3326): no sino e por e-mail, para os membros da caixa e os administradores.
# Um por queda e um lembrete 24 horas depois. A reserva é um UPDATE condicional antes do envio: duas rodadas ao mesmo tempo
# (troca de versão do painel) não repetem o aviso.
#
# Duas caixas na mesma sessão caem juntas: quem já recebeu o aviso por uma não recebe o da outra.
#
# O e-mail não passa pelas preferências, como o das outras caixas que desconectam (ChannelNotificationsMailer). Conta
# suspensa não recebe nada; e-mail não confirmado não recebe e-mail.
class Waha::Conexoes::Aviso
  TIPO = 'whatsapp_conexao'.freeze

  def initialize(conexao)
    @conexao = conexao
    @inbox = conexao.inbox
    @conta = conexao.account
  end

  def enviar_se_for_hora!
    return unless @conta.active?

    coluna = (:avisada_em if @conexao.avisar?) || (:lembrada_em if @conexao.lembrar?)
    enviar!(coluna) if coluna && reservar!(coluna)
  end

  private

  def reservar!(coluna)
    # rubocop:disable Rails/SkipsModelValidations -- UPDATE condicional: a reserva e a conferência são um passo só no banco
    reservou = Waha::Conexao.abertas.where(id: @conexao.id).where(coluna => nil).update_all(coluna => Time.current)
    # rubocop:enable Rails/SkipsModelValidations
    @conexao.reload if reservou == 1
  end

  def enviar!(coluna)
    (pessoas_da(@inbox) - ja_receberam(coluna)).each do |pessoa|
      no_sino(pessoa)
      por_email(pessoa) if pessoa.confirmed?
    end
  end

  def ja_receberam(coluna)
    avisadas = Waha::Conexao.abertas.where.not(coluna => nil).select(:inbox_id)
    Waha::Conexoes::MesmaSessao.outras(@inbox).where(account_id: @conta.id, id: avisadas).flat_map { |inbox| pessoas_da(inbox) }
  end

  def pessoas_da(inbox)
    vinculos = @conta.account_users.human
    vinculos.where(user_id: inbox.inbox_members.select(:user_id)).or(vinculos.administrator).includes(:user).map(&:user)
  end

  # O sino de uma pessoa que falhar não para os outros, nem o e-mail dela.
  def no_sino(pessoa)
    Notification.create!(notification_type: TIPO, user: pessoa, account: @conta, primary_actor: @conexao)
  rescue ActiveRecord::ActiveRecordError => e
    Rails.logger.error("[waha][aviso] sino não saiu inbox=#{@inbox.id} user=#{pessoa.id}: #{e.class}")
  end

  def por_email(pessoa)
    AdministratorNotifications::ChannelNotificationsMailer.with(account: @conta).waha_disconnect(@conexao, pessoa).deliver_later
  end
end
