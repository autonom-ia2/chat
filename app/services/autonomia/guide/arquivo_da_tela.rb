# O arquivo que a tela abre por um link assinado (#4082): o PDF do seguro e o original de uma fonte do agente.
#
# O link vale como uma chave: quem o tiver abre sem senha. O Guia nunca o recebe. O que ele recebe é o texto do arquivo,
# lido aqui no servidor, e só depois de a plataforma responder que esta pessoa pode abri-lo (`Consulta#requisitar`).
#
# O texto comprido vem em partes, como qualquer registro grande (`EmPartes`).
class Autonomia::Guide::ArquivoDaTela
  PARAMETRO = ':'.freeze
  LEITURAS = {
    'relacionamentos/seguros/:id/pdf' => ->(conta, id) { ::Carteira::Apolice.find_by(account_id: conta.id, id: id)&.pdf },
    'autonomia/agents/:agent_id/sources/:source_id/file' => lambda { |conta, agente, fonte|
      ::Autonomia::Agents::Source.da_agente.find_by(account_id: conta.id, autonomia_agent_id: agente, id: fonte)&.file
    }
  }.freeze
  SEM_TEXTO = 'Não deu para tirar texto deste arquivo: ele pode ser só imagem, como um PDF escaneado, ou de um tipo sem texto.'.freeze
  NAO_ABRIU = 'Não consegui abrir este arquivo agora.'.freeze

  def initialize(account)
    @account = account
  end

  # O corpo que o Guia lê no lugar do link, quando o caminho é o de um destes arquivos. Nos outros, o corpo como veio.
  def na_leitura(caminho, corpo)
    achar, ids = leitura_de(caminho)
    achar ? JSON.generate(conteudo(achar.call(@account, *ids))) : corpo
  end

  private

  def leitura_de(caminho)
    pedidos = caminho.to_s.delete_prefix(::Autonomia::Guide::Rotas.caminho(@account.id, [''])).split('/')
    recurso, achar = LEITURAS.find { |nome, _achar| mesmo?(nome.split('/'), pedidos) }
    return if achar.nil?

    [achar, recurso.split('/').zip(pedidos).filter_map { |parte, pedido| CGI.unescape(pedido) if parte.start_with?(PARAMETRO) }]
  end

  def mesmo?(partes, pedidos)
    partes.size == pedidos.size && partes.zip(pedidos).all? { |parte, pedido| parte.start_with?(PARAMETRO) || parte == pedido }
  end

  def conteudo(arquivo)
    blob = arquivo&.blob
    return { erro: NAO_ABRIU } if blob.nil?

    texto = ::Autonomia::Guide::LeitorDeMidia.new(account: @account).ler(blob)
    # O texto vai na frente: num arquivo comprido, a primeira parte já é o começo dele.
    { **(texto.present? ? { texto_do_arquivo: texto } : { sem_texto: SEM_TEXTO }), arquivo: blob.filename.to_s }
  rescue StandardError => e
    Rails.logger.warn("[autonomia][guide][arquivo_da_tela] account=#{@account.id} #{e.class}: #{e.message}")
    { erro: NAO_ABRIU }
  end
end
