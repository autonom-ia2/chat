# Cuidar dos comentários (#4039): o post promete mandar algo a quem comentar? Quem desliga o envio no privado num post desses deixa de
# entregar o que prometeu, e o último passo da tela avisa antes de guardar (CuidarDono).
#
# Quem lê a legenda é a IA (ConviteDaLegenda), aqui também com o que a foto mostra. O aviso ajuda e não trava: sem legenda, sem chave, com a
# IA fora do ar ou sem certeza, `promises: false`, e a tela segue sem ele. É uma ida curta, dentro da requisição, à parte da Prévia, que já
# faz várias, e a mesma legenda não é perguntada de novo: abrir o passo outra vez não gasta.
class Crm::MetaAds::ComentariosIa::Promessa
  FEATURE = Crm::MetaAds::ComentariosIa::Classificador::FEATURE_DA_TELA

  def initialize(account:, fonte:)
    @account = account
    @fonte = fonte
  end

  # { promises: true | false }
  def call
    convite = Crm::MetaAds::ComentariosIa::ConviteDaLegenda.new(account: @account, legenda: @fonte.legenda, foto: foto, feature: FEATURE)
    { promises: convite.convida?(na_duvida: false) }
  end

  private

  def foto
    network, rede = @fonte.redes.first
    network && Crm::MetaAds::ComentariosIa::Foto.texto_para_ia(@account, network, rede[:post_id])
  end
end
