# O aviso no sino "o chat está no ar" (#3931): quem cuida dos canais fica sabendo, sem precisar ficar na tela, que o código
# colado funcionou. Só no painel, uma vez por canal.
#
# Quem chama é o Widget::VistoNoSiteJob, depois de gravar o sinal. Só conta a visita que veio do site do próprio canal: outro
# endereço (a página de teste de quem montou o site, por exemplo) não avisa nem gasta o aviso.
#
# A marca (`site_aviso_no_ar_em`) é um UPDATE condicional: de duas visitas ao mesmo tempo, só uma avisa. Marca e avisos vão na
# mesma transação:
# - uma pessoa que falha não para as outras, e a marca fica: avisar de novo repetiria para quem já recebeu;
# - se ninguém recebeu (ou o processo caiu no meio), a marca volta, o job tenta de novo e, esgotadas as tentativas, a próxima
#   visita avisa.
#
# Conta sem a jornada nova (`conectar_site_novo`): marca sem avisar, para não chegar aviso velho quando ligarem. Conta
# suspensa: nem marca, porque o chat não abre no site dela; quando ela voltar, a primeira visita é a que vale.
#
# Deploy: a versão anterior a esta não sabe ler o aviso (a lista do sino de quem recebeu dá erro). A flag é o que separa as
# duas etapas: sem ela nenhum aviso é gravado. Ligar em mais contas só quando voltar a versão não leve a uma anterior a esta.
class Widget::AvisoDeChatNoAr
  TIPO = 'site_no_ar'.freeze
  FLAG = 'conectar_site_novo'.freeze
  CHAVE = 'inbox_manage'.freeze

  class NinguemRecebeu < StandardError; end

  def initialize(web_widget, origem)
    @web_widget = web_widget
    @conta = web_widget.account
    @origem = origem
  end

  def perform
    return if @web_widget.site_aviso_no_ar_em.present? || @web_widget.inbox.nil?
    return unless @conta.active? && Widget::EnderecoDoSite.mesmo_site?(@origem, @web_widget.website_url)

    # O texto que chega na hora pelo painel sai no idioma da conta, e não no do pedido do visitante do site. Na lista, cada
    # pessoa lê no idioma dela.
    I18n.with_locale(LOCALE_PREFERENCE_ALIASES.fetch(@conta.locale.to_s, @conta.locale.to_s)) do
      Channel::WebWidget.transaction { avisar_todos if marcar! && @conta.feature_enabled?(FLAG) }
    end
  end

  private

  def marcar!
    # rubocop:disable Rails/SkipsModelValidations -- a conferência e a marca são um passo só no banco
    Channel::WebWidget.where(id: @web_widget.id, site_aviso_no_ar_em: nil).update_all(site_aviso_no_ar_em: Time.current) == 1
    # rubocop:enable Rails/SkipsModelValidations
  end

  def avisar_todos
    pessoas = quem_cuida_dos_canais
    receberam = pessoas.count { |pessoa| avisar(pessoa) }
    raise NinguemRecebeu, "canal #{@web_widget.id}" if pessoas.any? && receberam.zero?
  end

  # Administradores e quem tem a chave numa função personalizada, que só existe no Enterprise: carregada junto, sem uma
  # consulta por pessoa.
  def quem_cuida_dos_canais
    junto = AccountUser.reflect_on_association(:custom_role) ? %i[user custom_role] : %i[user]
    @conta.account_users.human.includes(*junto).select { |vinculo| vinculo.permission_granted?(CHAVE) }.filter_map(&:user)
  end

  # A transação de dentro (savepoint) deixa as outras pessoas seguirem quando o banco recusa uma.
  def avisar(pessoa)
    Notification.transaction(requires_new: true) do
      Notification.create!(notification_type: TIPO, user: pessoa, account: @conta, primary_actor: @web_widget,
                           meta: { 'site' => Widget::EnderecoDoSite.para_ler(@origem) })
    end
    true
  rescue StandardError => e
    Rails.logger.error("[chat_no_ar] aviso não saiu canal=#{@web_widget.id} user=#{pessoa.id}: #{e.class}")
    false
  end
end
