# Este contato é (#2084/#2085): ler e gravar a relação do contato (interessado, parceiro do mercado, não é negócio).
# Só com a flag `contato_relacao` da conta; desligada, a rota responde 404 e a tela nem aparece.
#
# Ler segue a regra de ver a origem do contato (ContactPolicy#origins?): a escolha aparece no painel da conversa, para
# quem vê a conversa, e na ficha do contato. Gravar é editar o contato (ContactPolicy#update?, contact_manage no EE).
#
#   GET /api/v1/accounts/:account_id/crm/contacts/:contact_id/relacao
#     -> { relacao, cardsAbertos, podeEditar }  (cardsAbertos: os abertos que a pessoa pode arquivar, para perguntar "Arquivar?")
#   PUT /api/v1/accounts/:account_id/crm/contacts/:contact_id/relacao  { relacao, arquivar_cards, desfazer, marca_vista }
#     -> { relacao, cardsArquivados, cardsNaoArquivados }; com desfazer, também { perguntar }, conferido depois de desfazer
#
# Pessoa próxima (#4009), só com a flag `agente_sabe_quem_fala`: a relação `proxima` é aceita, e o GET leva também
# { marcadaEm, marcadaPor: { id, name }, perguntar, caixasComAgente }; o PUT, só { marcadaEm }. `desfazer` volta ao contato
# que ninguém marcou, e vale também com a flag desligada depois: a tela que ficou aberta nunca grava uma marca no lugar de
# desfazer a dela.
# `marca_vista` é a `marcadaEm` que a tela mostrava (nula: ninguém tinha marcado). Se já há outra, nada é gravado, e o PUT responde a
# relação que vale com `recusada: true`. Sem a chave no pedido, a escolha é gravada.
# `caixasComAgente` traz as caixas do contato com um agente ligado: nas outras a IA não responde ali, e a tela não promete.
# `marcadaPor` é nil quando quem marcou saiu da conta. `perguntar` (Crm::Relacao::Pergunta) só vem true para administrador
# que pode editar: a pergunta é sobre quem é próximo do dono, e o "Não" de outra pessoa a calaria para ele.
class Api::V1::Accounts::Crm::Contacts::RelacoesController < Api::V1::Accounts::Crm::BaseController
  before_action :ensure_feature!
  before_action :fetch_contact

  def show
    authorize @contact, :origins?
    render json: { relacao: ::Crm::Relacao.que_vale(@contact), cardsAbertos: cards_abertos.size, podeEditar: policy(@contact).update?, **marcacao }
  end

  def update
    authorize @contact, :update?
    return render_unprocessable('crm.relacao.invalid') unless relacao_aceita? && desfazer_aceito? && marca_vista_aceita?

    resultado = ::Crm::Relacao::Marcar.new(contact: @contact, user: Current.user, account_user: Current.account_user,
                                           relacao: params[:relacao], arquivar_cards: arquivar_cards?, desfazer: desfazer?, **marca_vista).perform
    render json: { relacao: resultado[:relacao], cardsArquivados: resultado[:cards_arquivados],
                   cardsNaoArquivados: resultado[:cards_nao_arquivados], **quando, **resultado.slice(:recusada),
                   **(desfazer? ? { perguntar: perguntar? } : {}) }
  end

  private

  def ensure_feature!
    head :not_found unless ::Crm::Relacao.ligada?(Current.account)
  end

  def fetch_contact
    @contact = Current.account.contacts.find(params[:contact_id])
  end

  def relacao_aceita?
    Contact.defined_enums.fetch('relacao').key?(params[:relacao].to_s) && ::Crm::Relacao.aceita?(Current.account, params[:relacao])
  end

  def arquivar_cards?
    ActiveModel::Type::Boolean.new.cast(params[:arquivar_cards]) == true
  end

  def desfazer?
    ActiveModel::Type::Boolean.new.cast(params[:desfazer]) == true
  end

  # Só sim ou não: o Boolean do Rails lê qualquer outro texto como sim, e apagaria a marca.
  def desfazer_aceito?
    ['', 'true', 'false'].include?(params[:desfazer].to_s)
  end

  # Nula ou um número inteiro. O resto não vira "ninguém tinha marcado": seria gravar sem saber o que a tela mostrava.
  def marca_vista_aceita?
    return true if params[:marca_vista].nil?

    !params[:marca_vista].is_a?(Float) && Integer(params[:marca_vista], exception: false).present?
  end

  def marca_vista
    params.key?(:marca_vista) ? { marca_vista: params[:marca_vista]&.to_i } : {}
  end

  def quando
    ::Crm::Relacao.proxima_ligada?(Current.account) ? { marcadaEm: @contact.relacao_marcada_em&.to_i } : {}
  end

  def marcacao
    return {} unless ::Crm::Relacao.proxima_ligada?(Current.account)

    quem = Current.account.users.find_by(id: @contact.relacao_marcada_por_id) if @contact.relacao_marcada_por_id
    { **quando, marcadaPor: quem && { id: quem.id, name: quem.available_name }, perguntar: perguntar?,
                caixasComAgente: pergunta.caixas_com_agente }
  end

  def perguntar?
    return false unless Current.account_user&.administrator? && policy(@contact).update?

    pergunta.em_aberto? && pergunta.ia_atende?
  end

  def pergunta
    @pergunta ||= ::Crm::Relacao::Pergunta.new(@contact)
  end

  # Os mesmos cards que o "Arquivar" alcança (Crm::Relacao::Marcar.arquivaveis): a pergunta não promete mais do que faz.
  def cards_abertos
    ::Crm::Relacao::Marcar.arquivaveis(contact: @contact, user: Current.user, account_user: Current.account_user)
  end
end
