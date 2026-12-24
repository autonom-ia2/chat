# A leitura do PDF anexado a um seguro (E6.2, #2899), como a tela pergunta até ela terminar:
#   { leituraId:, estado: 'lendo' }
#   { leituraId:, estado: 'lido', ficaParaConferir:, outraApolice:, mudancas: [...] } (Carteira::Pdf::OQueMudou)
#   { leituraId:, estado: 'recusado', recusa: 'nao_e_apolice' }
#   { leituraId:, estado: 'falhou', recusa: 'nao_deu_para_ler' }
# A leitura é procurada só entre as do anexar deste seguro, na conta dele; a que não existe mais (guardada, ou que saiu
# na limpeza) responde `leitura_expirou`. O item que passou do tempo limite na fila conta como `falhou`, mesmo antes de
# o job chegar a ele (Carteira::LerItem::PRAZO): a tela nunca espera para sempre.
#
# `ficaParaConferir` (#4066): o PDF é da renovação, de outro segurado ou tem o número de outro seguro. Nada dele se compara com
# este: `mudancas` vai vazia, a tela guarda só o PDF (`usar: []`), e o aviso já fica no seguro (Carteira::Pdf::Aceitar). Na
# conta que não confere o PDF (Carteira::Coberturas.confere?) não há aviso, e é sempre `false`.
class Carteira::Pdf::Andamento
  NAO_E_APOLICE = Carteira::Leitor::Resultado::NAO_E_APOLICE
  NAO_DEU = Carteira::Leitor::Resultado::NAO_DEU
  DIFERENCA = Carteira::Coberturas::Diferenca
  FICAM_PARA_CONFERIR = [DIFERENCA::RENOVACAO, DIFERENCA::OUTRO, DIFERENCA::NUMERO].freeze

  def initialize(apolice, leitura_id)
    @apolice = apolice
    @leitura_id = leitura_id
  end

  def call
    item = Carteira::LeituraItem.where(leitura_id: Carteira::Leitura.do_anexar.select(:id))
                                .find_by(leitura_id: @leitura_id, account_id: @apolice.account_id, apolice_id: @apolice.id)
    raise CustomExceptions::CarteiraRecusa, 'leitura_expirou' unless item

    { leituraId: item.leitura_id }.merge(do_item(item))
  end

  private

  def do_item(item)
    case item.estado
    when 'lido' then { estado: 'lido' }.merge(do_lido(item))
    when 'recusado' then { estado: 'recusado', recusa: NAO_E_APOLICE }
    when 'lendo' then demorou?(item) ? falhou : { estado: 'lendo' }
    else falhou
    end
  end

  def do_lido(item)
    return { ficaParaConferir: true, outraApolice: false, mudancas: [] } if fica_para_conferir?(item)

    { ficaParaConferir: false }.merge(Carteira::Pdf::OQueMudou.new(@apolice, item).call)
  end

  def fica_para_conferir?(item)
    Carteira::Coberturas.confere?(@apolice.account) &&
      FICAM_PARA_CONFERIR.include?(DIFERENCA.do_item(@apolice, item).call.to_h['caso'])
  end

  def demorou?(item)
    item.created_at < Carteira::LerItem::PRAZO.ago
  end

  def falhou
    { estado: 'falhou', recusa: NAO_DEU }
  end
end
