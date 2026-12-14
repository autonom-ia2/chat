# Os textos do aviso de queda do WhatsApp (#3326), no idioma e no fuso da conta: o do sino e os do e-mail. O do sino
# acompanha o estado da linha: caiu, continua fora, voltou.
class Waha::Conexoes::Textos
  def initialize(conexao)
    @conexao = conexao
    @conta = conexao.account
  end

  def titulo_do_sino
    t('sino.titulo')
  end

  # O cartão do sino põe em negrito o que vem antes do primeiro ":", por isso começa pelo nome da caixa.
  def sino
    return t('sino.voltou', quando: curta(@conexao.voltou_em)) if @conexao.voltou_em && @conexao.reconectada_por.nil?
    return t('sino.voltou_por', quem: @conexao.reconectada_por.name, quando: curta(@conexao.voltou_em)) if @conexao.voltou_em

    t(@conexao.lembrada_em ? 'sino.continua' : 'sino.caiu', quando: curta(@conexao.caiu_em))
  end

  # `caminho`: como a pessoa reconecta (Waha::Conexoes::QuemReconecta), ou nil para quem só pode pedir.
  def email(pessoa, caminho, pedir_para)
    tipo = @conexao.lembrada_em ? 'continua' : 'caiu'
    {
      'assunto' => t("email.#{tipo}"), 'titulo' => t("email.#{tipo}"), 'ola' => t('email.ola', nome: pessoa.name),
      'desde' => t('email.desde', quando: longa(@conexao.caiu_em)), 'efeito' => t('email.efeito'),
      'o_que_fazer' => [caminho ? t('email.como_reconectar') : pedir(pedir_para), (t('email.ultimo') if @conexao.lembrada_em)].compact.join(' '),
      'botao' => t(caminho ? 'email.reconectar' : 'email.ver_a_caixa'), 'rodape' => t('email.rodape')
    }
  end

  private

  def pedir(nomes)
    return t('email.pedir_a_administrador') if nomes.empty?

    t('email.pedir', nomes: nomes.join(t('email.ou')))
  end

  def curta(quando)
    no_fuso(quando).strftime(t('curta'))
  end

  # Os nomes de dia e mês não existem em pt_BR no Rails daqui.
  def longa(quando)
    hora = no_fuso(quando)
    t('longa', semana: t('semana')[hora.wday], dia: hora.day, mes: t('meses')[hora.month - 1], hora: hora.strftime(t('hora')))
  end

  def no_fuso(quando)
    quando.in_time_zone(Crm::Timezone::Resolver.new(account: @conta).name_or_default)
  end

  def t(chave, **valores)
    I18n.t("waha.conexao.#{chave}", locale: idioma, caixa: @conexao.inbox.name, **valores)
  end

  def idioma
    @idioma ||= begin
      escolhido = LOCALE_PREFERENCE_ALIASES.fetch(@conta.locale.to_s, @conta.locale.to_s)
      I18n.exists?('waha.conexao.curta', escolhido) ? escolhido : I18n.default_locale
    end
  end
end
