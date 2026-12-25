# Como o cartão da campanha escreve o dia e a hora, já no fuso da conta.
module Autonomia::Guide::CartaoDaCampanha::DiaEHora
  private

  # "24/12 (quinta)". Longe de hoje, com o ano: um ano trocado não pode passar despercebido.
  def dia(quando)
    formato = quando > 6.months.from_now ? 'dia_com_ano' : 'dia'
    quando.strftime(I18n.t("autonomia.guide.campanha.#{formato}", semana: I18n.t('autonomia.guide.campanha.dias')[quando.wday]))
  end

  # "10h", ou "10h30".
  def hora_curta(quando) = quando.strftime(I18n.t("autonomia.guide.campanha.#{quando.min.zero? ? 'hora_cheia' : 'hora_quebrada'}"))
end
