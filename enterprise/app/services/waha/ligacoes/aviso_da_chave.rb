# O aviso no sino aos administradores da conta quando o resumo das ligações para por causa da chave da OpenAI da conta
# (#3508): recusada (`chave_invalida`) ou sem crédito (`sem_credito`). Só o administrador resolve, na página da
# integração, para onde o aviso leva. Um aviso por problema e conta a cada JANELA, não um por ligação.
class Waha::Ligacoes::AvisoDaChave
  JANELA = 24.hours.to_i
  APP = 'crm_kanban_ai'.freeze

  def initialize(account, estado)
    @account = account
    @estado = estado
  end

  def avisar
    hook = @account.hooks.find_by(app_id: APP)
    return if hook.nil?
    return unless ::Redis::Alfred.set("waha:ligacao:aviso_da_chave:#{@estado}:#{@account.id}", 1, nx: true, ex: JANELA)

    @account.administrators.each do |admin|
      Notification.create!(notification_type: :ia_da_conta, user: admin, account: @account, primary_actor: hook,
                           meta: { 'estado' => @estado })
    end
  end
end
