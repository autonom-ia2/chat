# Guia da Plataforma — onboarding, suporte e ações na conta. NÃO admin-only (qualquer perfil da conta
# usa). Gated pela elegibilidade Autonomia (ENV master + chave de IA do Kanban por conta) — o mesmo
# gate que faz o Guia nascer sozinho.
#
# Ele responde, orienta, lê a conta e muda a conta (#855): o que tem desfazer ele faz no próprio
# turno, anotado em `Autonomia::Guide::Execucao`; o que não tem volta ele propõe, e só `executar_acao`
# grava, depois do clique em confirmar na tela.
class Api::V1::Accounts::Autonomia::GuideController < Api::V1::Accounts::BaseController
  include ::Autonomia::PerguntaRepetida

  before_action :ensure_guide_enabled

  # #572 — a pergunta NÃO é respondida aqui. Esta ação abre o pedido, põe o
  # Guia para trabalhar num job e devolve na hora; a tela busca a resposta em
  # `resposta`.
  #
  # Antes a resposta saía desta requisição, e o `rack-timeout` de produção mata
  # qualquer requisição aos 15 segundos: em 21/09/2026 uma pergunta que exigiu
  # duas leituras morreu aos 15,2s com erro 500.
  #
  # #861 — a pergunta entra numa conversa guardada. Sem `conversa_id`, abre uma
  # nova; com o id de uma conversa de outra pessoa, responde 404.
  #
  # #4083 — a tela pode mandar o `pedido_id` que ela mesma sorteou. Se a internet cair sem ela saber se a pergunta
  # chegou, ela manda outra vez com o mesmo id, e o Guia responde uma vez só.
  def chat
    # #935 — a primeira pergunta de um administrador planta as vigias padrão da conta (escrita só em POST).
    ::Autonomia::Guide::VigiasPadrao.plantar(Current.account, Current.account_user)
    repetida = pergunta_repetida
    return receber_de_novo(repetida) if repetida

    turno, historico = abrir_turno
    return head :not_found if turno.nil?

    encaminhar(turno.pedido_id, turno.conversa, historico)
  rescue ActiveRecord::RecordInvalid, ActiveRecord::RecordNotUnique
    # As duas idas chegaram juntas, e a outra abriu o turno primeiro.
    repetida = pergunta_repetida
    raise if repetida.nil?

    receber_de_novo(repetida)
  end

  # O estado do pedido e, quando pronto, a resposta — com os mesmos campos que a
  # tela sempre recebeu: text, navigation, grounded, confidence, available,
  # escalate, acao, retido e artigo (o artigo da Central que o Guia leu, para o
  # botão "Ler o artigo completo").
  #
  # Pedido de outra pessoa responde 404, igual a pedido que não existe: a
  # resposta foi montada com a permissão de quem perguntou.
  def resposta
    pedido = ::Autonomia::Guide::Pedido.ler(params[:id], account: Current.account, user: Current.user)
    return head :not_found if pedido.nil?

    render json: pedido
  end

  # #536 — o Guia PREPARA a ação e devolve o texto que a pessoa lê antes de
  # confirmar. Nada acontece aqui.
  def preparar_acao
    descricao = acoes.descrever(params[:acao], dados_do_pedido)
    render json: { acao: params[:acao], descricao: descricao }
  rescue ::Autonomia::Guide::Acoes::Recusada => e
    render json: { error: e.message }, status: :unprocessable_entity
  end

  # Só chega aqui depois da confirmação explícita na tela.
  #
  # #861 — com `pedido_id`, o desfecho fica no turno: reabrir a conversa mostra
  # a ação feita (ou o motivo da falha), e não os botões de novo.
  #
  # A proposta guardada volta com os botões em qualquer aba ou aparelho. Uma
  # ação que o turno já marca como feita não roda de novo (409, com o resultado
  # guardado). #4083 — nem a que começou e ficou sem desfecho (`AcaoConfirmada`).
  def executar_acao = levar_ao_desfecho(repeticao: false)

  # #4083 — a tela volta aqui sozinha, com o mesmo pedido, até saber no que deu.
  # Endereço próprio: no deploy, o servidor antigo não o conhece e responde 404,
  # em vez de executar de novo uma ação que o novo já começou.
  def repetir_acao = levar_ao_desfecho(repeticao: true)

  # #4085 — o "Não" no cartão, guardado: ao reabrir a conversa, a pessoa volta para a próxima ação que falta responder,
  # e não para a que já recusou. Confirmada antes em outra aba, a resposta diz no que deu, e o cartão mostra isso.
  #
  # `cancelar_campanha`: o "Cancelar campanha" do cartão já feito, ou, com `execucao_id` e `passo`, da que o Guia marcou direto.
  # Devolve como a campanha ficou na conta.
  def recusar_acao
    return cancelar_campanha if ActiveModel::Type::Boolean.new.cast(params[:cancelar_campanha])

    desfecho = ::Autonomia::Guide::AcaoConfirmada.new(account: Current.account, user: Current.user, account_user: Current.account_user,
                                                      pedido: { pedido_id: params[:pedido_id] }).recusar
    return head :no_content if desfecho.nil?

    render json: { acao_estado: desfecho.estado, mensagem: desfecho.mensagem, tela: desfecho.tela, execucao: desfecho.execucao }.compact
  end

  # #857 — um arquivo que a pessoa anexou na conversa. Sobe aqui e volta como signed_id; quem lê é o
  # job da pergunta, pelos extratores da base de conhecimento. O tipo sai do CONTEÚDO (Marcel), não
  # do nome nem do header do navegador.
  def arquivo
    file = params[:file]
    return render json: { error: I18n.t('autonomia.guide.file.required') }, status: :unprocessable_entity if file.blank?

    content_type = Marcel::MimeType.for(file.tempfile, name: file.original_filename).to_s
    erro = ::Autonomia::Guide::Arquivos.recusa(file, content_type)
    return render json: { error: erro }, status: :unprocessable_entity if erro

    file.tempfile.rewind
    blob = ActiveStorage::Blob.create_and_upload!(
      io: file.tempfile, filename: file.original_filename, content_type: content_type, identify: false,
      metadata: ::Autonomia::Guide::Arquivos.metadata(Current.account)
    )
    render json: { signed_id: ::Autonomia::Guide::Arquivos.assinar(blob), nome: blob.filename.to_s }
  end

  # #857 — a pessoa fala com o Guia pelo microfone. O áudio vira texto na hora e volta para o campo,
  # para ela conferir antes de enviar; o arquivo é apagado assim que a transcrição sai. Áudio curto
  # (a tela limita a gravação), para caber no teto de 15s da requisição.
  def transcricao
    file = params[:file]
    content_type = tipo_da_gravacao(file)
    return render json: { error: I18n.t('autonomia.guide.file.not_audio') }, status: :unprocessable_entity unless audio?(file, content_type)

    # Com a marca do Guia: se a requisição cair antes do `ensure`, a limpeza diária apaga o áudio.
    blob = ActiveStorage::Blob.create_and_upload!(io: file.tempfile, filename: file.original_filename,
                                                  content_type: content_type, identify: false,
                                                  metadata: ::Autonomia::Guide::Arquivos.metadata(Current.account))
    render json: { texto: ::Autonomia::Guide::LeitorDeMidia.new(account: Current.account).ler(blob) }
  ensure
    blob&.purge
  end

  # #855 — o que o Guia fez para esta pessoa nesta conta, ainda dentro do prazo
  # de desfazer. É daqui que a pessoa desfaz depois de recarregar a tela.
  def execucoes
    lista = ::Autonomia::Guide::Execucao.de(Current.account, Current.user).vigentes
                                        .order(created_at: :desc).limit(LIMITE_DE_EXECUCOES).includes(:tarefa)
    # #936 — os lotes de uma tarefa longa aparecem como uma linha só.
    render json: { execucoes: ::Autonomia::Guide::Execucao.resumos(lista) }
  end

  # Só quem pediu desfaz: a execução saiu com a permissão dela. De outra pessoa
  # responde 404, igual a uma que não existe.
  def desfazer
    execucao = ::Autonomia::Guide::Execucao.de(Current.account, Current.user).find_by(id: params[:id])
    return head :not_found if execucao.nil?

    ::Autonomia::Guide::Desfazer.new(execucao: execucao, user: Current.user).perform
    render json: { execucao: execucao.reload.resumo }
  rescue ::Autonomia::Guide::Desfazer::Recusado => e
    render json: { error: e.message }, status: :unprocessable_entity
  end

  private

  MAX_AUDIO_DE_VOZ = 5.megabytes
  # O microfone do navegador grava num recipiente de vídeo — WebM no Chrome, MP4 no Safari — e o
  # detector de tipo os chama de vídeo. Para a voz gravada no Guia, é áudio.
  GRAVACAO_DE_VOZ = { 'video/webm' => 'audio/webm', 'video/mp4' => 'audio/mp4' }.freeze

  def tipo_da_gravacao(file)
    return '' if file.blank?

    detectado = Marcel::MimeType.for(file.tempfile, name: file.original_filename).to_s
    GRAVACAO_DE_VOZ.fetch(detectado, detectado)
  end

  def audio?(file, content_type)
    file.present? && ::Autonomia::Guide::LeitorDeMidia.tipo(content_type) == 'audio' && file.size <= MAX_AUDIO_DE_VOZ
  end

  LIMITE_DE_EXECUCOES = 50

  # O corpo da ação é conteúdo livre (os campos do recurso), então não cabe strong
  # params por campo: quem autoriza é o endpoint real, chamado com o token de quem
  # pediu. Aqui só tiramos o invólucro do Rails.
  def dados_do_pedido
    bruto = params[:dados]
    return {} if bruto.blank?

    bruto.respond_to?(:to_unsafe_h) ? bruto.to_unsafe_h.deep_symbolize_keys : bruto.to_h.deep_symbolize_keys
  end

  def acoes
    ::Autonomia::Guide::Acoes.new(account: Current.account, user: Current.user,
                                  account_user: Current.account_user)
  end

  # Quem perguntou, o quê, o histórico, a tela e o idioma: tudo o que o job precisa, serializável.
  def pergunta(historico, mensagem)
    { 'account_id' => Current.account.id, 'user_id' => Current.user.id,
      'mensagem' => mensagem, 'historico' => historico,
      'tela' => params[:route_context].to_s, 'parametros' => parametros_da_tela, 'contexto_tela' => contexto_da_tela,
      'locale' => I18n.locale.to_s,
      'arquivos' => Array(params[:arquivos]).map(&:to_s).first(::Autonomia::Guide::Arquivos::MAX_POR_TURNO) }
  end

  # O turno que saiu com um acesso que a pessoa perdeu não aparece na conversa, e aqui também não.
  def cancelar_campanha
    return cancelar_campanha_do_passo if params[:execucao_id].present?

    turno = ::Autonomia::Guide::Turno.de(Current.account, Current.user).find_by!(pedido_id: params[:pedido_id].to_s)
    return head :not_found if ::Autonomia::Guide::AcessoDoTurno.new(Current.account_user).esconde?(turno)

    ::Autonomia::Guide::CartaoDaCampanha::NaConta.do_turno(turno)&.cancelar
    render json: { execucao: turno.feito_pelo_sim }.compact
  end

  # Só quem pediu cancela por aqui, como no `desfazer`.
  def cancelar_campanha_do_passo
    execucao = ::Autonomia::Guide::Execucao.de(Current.account, Current.user).find_by(id: params[:execucao_id])
    return head :not_found if execucao.nil?

    execucao.campanha_do_passo(params[:passo].to_i)&.cancelar
    render json: { execucao: execucao.reload.resumo }
  end

  def levar_ao_desfecho(repeticao:)
    pedido = { acao: params[:acao], dados: dados_do_pedido, pedido_id: params[:pedido_id],
               agora: ActiveModel::Type::Boolean.new.cast(params[:agora]) }
    render_desfecho(::Autonomia::Guide::AcaoConfirmada.new(account: Current.account, user: Current.user, account_user: Current.account_user,
                                                           pedido: pedido, repeticao: repeticao).perform)
  end

  def render_desfecho(desfecho)
    feita = desfecho.estado == ::Autonomia::Guide::Turno::ACAO_FEITA
    if feita && desfecho.na_hora
      return render json: { mensagem: desfecho.mensagem, descricao: desfecho.descricao, execucao: desfecho.execucao }.compact
    end

    recusada = [::Autonomia::Guide::Turno::ACAO_FALHOU, ::Autonomia::Guide::AcaoConfirmada::HORA_PASSOU].include?(desfecho.estado)
    render json: { error: feita ? I18n.t('autonomia.guide.already_done') : desfecho.mensagem, acao_estado: desfecho.estado,
                   mensagem: desfecho.mensagem, tela: desfecho.tela, descricao: desfecho.descricao, execucao: desfecho.execucao }.compact,
           status: recusada ? :unprocessable_entity : :conflict
  end

  # A conversa só existe para quem a começou. Id de outra pessoa (ou que não
  # existe) vira nil, e a ação responde 404.
  def conversa_do_pedido
    conversas = ::Autonomia::Guide::Conversa.de(Current.account, Current.user)
    return conversas.find_by(id: params[:conversa_id]) if params[:conversa_id].present?

    conversas.create!(titulo: ::Autonomia::Guide::Conversa.titulo_para(params[:message]))
  end

  # O histórico sai dos turnos guardados. O `history` do cliente vale só quando a
  # conversa ainda não tem turno: é o caso da tela antiga, que não manda
  # `conversa_id`, durante o deploy blue/green. Depois dele, o parâmetro sai.
  def historico_de(conversa)
    turnos = conversa.historico
    turnos.any? ? turnos : history_param
  end

  def ensure_guide_enabled
    head :not_found unless ::Autonomia::Guide::Seed.eligible?(Current.account)
  end

  # Robusto: aceita só itens hash/params (string/símbolo); um item malformado (ex.: "x") não derruba
  # o endpoint com TypeError antes do rescue do serviço. O teto é cortado aqui, porque esta lista não passa por
  # `Conversa#historico`.
  def history_param
    itens = Array(params[:history]).select { |h| h.is_a?(Hash) || h.is_a?(ActionController::Parameters) }
    itens.last(::Autonomia::Guide::Chat::MAX_HISTORY).map { |h| { role: h[:role].to_s, content: h[:content].to_s } }
  end

  # #934 — o que a pessoa tem aberto, selecionado e filtrado, com a forma conferida. É contexto, não
  # autorização: cada id ainda passa pela leitura prévia com a permissão dela (`Autonomia::Guide::Tela`).
  def contexto_da_tela
    catalogo = ::Autonomia::Guide::Consulta.new(account: Current.account, user: Current.user,
                                                account_user: Current.account_user).catalogo
    ::Autonomia::Guide::Tela::Forma.new(params[:tela], catalogo: catalogo).to_h
  end

  MAX_PARAMETROS_DA_TELA = 5

  # #859 — o registro aberto na tela (ex.: a automação 42), para o Guia saber do que a
  # pessoa fala. É contexto, não autorização: só entram números inteiros positivos, e a
  # conta não entra porque o Guia já sabe qual é.
  def parametros_da_tela
    bruto = params[:route_params]
    return {} unless bruto.respond_to?(:to_unsafe_h)

    bruto.to_unsafe_h.each_with_object({}) do |(chave, valor), saida|
      next if chave.to_s == 'accountId' || saida.size >= MAX_PARAMETROS_DA_TELA

      numero = Integer(valor.to_s, 10, exception: false)
      saida[chave.to_s.first(40)] = numero if numero&.positive?
    end
  end
end
