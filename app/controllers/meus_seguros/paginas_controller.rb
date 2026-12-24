# A página pública "Meus seguros" (#4145): a casca com a marca da corretora, a entrada, o pedido de link novo e o PDF. Sem
# login: quem autoriza é o segredo do link, que chega no corpo, mais o aparelho reconhecido (Carteira::MeusSeguros::Aparelho).
#
# Tudo mora em `/meus-seguros/<publico>`, para a marca do aparelho valer só ali. A casca não diz nada do segurado: o robô da
# prévia do WhatsApp lê "Meus seguros" e o nome da corretora. Endereço que não existe recebe a mesma casca, sem marca.
#
# Respostas da entrada: 200 com os seguros; 401 com a pergunta, igual em todo erro, e `pausa` depois de muitos; 410 quando o
# link não abre mais, com `linkNovo` dizendo se o segurado pode receber outro sozinho (o que a corretora cancelou, não); 404
# para o segredo errado.
class MeusSeguros::PaginasController < ActionController::Base # rubocop:disable Rails/ApplicationController
  LINGUAS = { 'pt' => 'pt-BR', 'en' => 'en' }.freeze

  skip_forgery_protection
  wrap_parameters false
  before_action :sem_guardar
  before_action :achar_link, except: :show

  def show
    link = Carteira::LinkDosSeguros.find_by(publico: params[:publico].to_s)
    conta = link&.account
    @marca = conta ? Carteira::MeusSeguros::Marca.new(conta).call : { nome: '' }
    @dados = { publico: link&.publico.to_s, marca: @marca, whatsapp: (Carteira::MeusSeguros::Marca.whatsapp(conta, link.inbox) if conta).to_s }
    @lingua = lingua(conta)
  end

  # POST /meus-seguros/:publico/abrir { segredo, resposta: { tipo, valor } }
  def abrir
    return nao_abre unless @link.vale?

    seguros = os_seguros(aparelho.donos)
    seguros ||= responder if params[:resposta].present?
    seguros ? mostrar(seguros) : perguntar
  end

  # POST /meus-seguros/:publico/link_novo { segredo }
  def link_novo
    return nao_abre if @link.cancelado?

    render json: { codigo: Carteira::MeusSeguros::LinkNovo.codigo!(@link) }
  end

  # GET /meus-seguros/:publico/pdf/:id — só para o aparelho reconhecido, conferido a cada pedido. O arquivo sai daqui mesmo:
  # um endereço de um minuto quebraria no celular lento, e poderia ser encaminhado.
  def pdf
    seguros = os_seguros(aparelho.donos) if @link&.vale?
    apolice = entrada.pdf(seguros, params[:id]) if seguros
    return redirect_to("#{Carteira::LinkDosSeguros::CAMINHO}/#{params[:publico]}") unless apolice

    send_data apolice.pdf.download, type: 'application/pdf', disposition: 'inline', filename: 'apolice.pdf'
  end

  private

  def sem_guardar
    response.headers.merge!('Cache-Control' => 'no-store', 'X-Robots-Tag' => 'noindex, nofollow, noarchive', 'Referrer-Policy' => 'no-referrer',
                            'X-Content-Type-Options' => 'nosniff')
  end

  def achar_link
    @link = action_name == 'pdf' ? Carteira::LinkDosSeguros.find_by(publico: params[:publico].to_s) : link_do_segredo
    @link = nil unless @link && Carteira::Acesso.liberada?(@link.account)
    render json: { linkNovo: false }, status: :not_found if @link.nil? && action_name != 'pdf'
  end

  def link_do_segredo = Carteira::LinkDosSeguros.com(params[:publico], params[:segredo])

  def entrada = @entrada ||= Carteira::MeusSeguros::Entrada.new(@link)

  def aparelho = @aparelho ||= Carteira::MeusSeguros::Aparelho.new(@link, cookies, seguro: request.ssl?)

  def os_seguros(donos) = (entrada.seguros(donos) if donos)

  def responder
    donos = entrada.conferir(params.permit(resposta: %i[tipo valor])[:resposta])
    return unless donos

    aparelho.lembrar(donos)
    os_seguros(donos)
  end

  def mostrar(seguros)
    @link.abriu!
    render json: { nome: Carteira::MeusSeguros.primeiro_nome(@link.contact), seguros: entrada.linhas(seguros) }
  end

  def perguntar
    pergunta = entrada.pergunta
    return nao_abre if pergunta.nil? || @link.vencido?

    render json: { pergunta: pergunta, pausa: entrada.pausa? }, status: :unauthorized
  end

  # Sem nada que se possa perguntar, só a corretora resolve.
  def nao_abre
    render json: { linkNovo: !@link.cancelado? && entrada.pergunta.present? }, status: :gone
  end

  def lingua(conta)
    pedida = request.headers['Accept-Language'].to_s.split(',').first.to_s.split('-').first.to_s.strip.downcase
    LINGUAS[pedida] || LINGUAS[conta&.locale.to_s.split('_').first.to_s] || 'pt-BR'
  end
end
