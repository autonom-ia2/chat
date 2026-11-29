# #3211 — o login do corretor na seguradora do agente contratado (`Autonomia::Agents::AcessoDaSeguradora`).
#
# GET  .../agents/:agent_id/acesso_da_seguradora                   -> o `payload_publico`, ou { estado: 'nao_conferido' }
#                                                                     enquanto ninguém gravou o login.
# POST .../agents/:agent_id/acesso_da_seguradora { login, senha }   -> confere na hora no fornecedor do modelo
#                                                                     (`Contratados::ConferirAcesso`) e devolve o
#                                                                     `payload_publico` (200 também com o login recusado,
#                                                                     que não grava nada: o acesso anterior fica).
#                                                                     Os campos são os do fornecedor do modelo
#                                                                     (`Seguradoras::Fornecedores.campos`; Universal:
#                                                                     login e senha); outro parâmetro é ignorado.
# A resposta nunca traz a senha nem o login inteiro, só a dica (R5); os dois saem filtrados do log do Rails e do Sentry
# (`filter_parameter_logging.rb`, `SentryHttpAuthScrubber`), e o Guia não grava o login (só na tela,
# `AcessoDaSeguradora::SO_NA_TELA_DO_GUIA`). A conferência cabe no prazo da requisição (`Universal::Cliente::LEITURA`):
# seguradora sem resposta vira `nao_conferido`/`indisponivel`, nunca 5xx. Agente de outra conta, de sistema ou que não é contratado:
# 404. Ler pede `autonomia_view`. Gravar é credencial de integração, que não se delega por função (CLAUDE.md, funções
# personalizadas): só o administrador, como as conexões e os tokens.
class Api::V1::Accounts::Autonomia::Agents::AcessoDaSeguradoraController < Api::V1::Accounts::Autonomia::BaseController
  include ::Autonomia::DadosDoContratado

  before_action :buscar_contratado
  before_action :somente_administrador, only: :create

  def show
    render json: @agent.acesso_da_seguradora&.payload_publico || { estado: ::Autonomia::Agents::Contratados::ConferirAcesso::ESTADO_PADRAO }
  end

  def create
    recusar_modelo_indisponivel!
    vazio = campos_do_fornecedor.find { |campo| credenciais[campo[:nome]].blank? }
    return render_acesso_incompleto(vazio[:nome]) if vazio

    acesso = ::Autonomia::Agents::Contratados::ConferirAcesso.new(agent: @agent, **credenciais.transform_keys(&:to_sym)).call
    render json: acesso.payload_publico
  end

  private

  # A flag do modelo desligada (ou sem o cofre): nada é conferido nem gravado, e a seguradora não é chamada. Conferir o
  # login não chama a IA, então não exige a chave de IA da conta (quem a exige é o Contratar e o turno).
  def recusar_modelo_indisponivel!
    modelo = ::Autonomia::Agents::Contratados.marca(@agent)['modelo']
    return if ::Autonomia::Agents::Contratados.liberado?(Current.account, modelo)

    raise ::Autonomia::Agents::Contratados::Contratar::Recusado, 'indisponivel'
  end

  def somente_administrador
    raise Pundit::NotAuthorizedError unless Current.account_user&.administrator?
  end

  def campos_do_fornecedor
    @campos_do_fornecedor ||= ::Autonomia::Seguradoras::Fornecedores.campos(
      ::Autonomia::Seguradoras::Fornecedores.do_modelo(::Autonomia::Agents::Contratados.marca(@agent)['modelo'])
    )
  end

  # Só os campos do fornecedor, por nome: sem os espaços das pontas; o campo `segredo` como foi digitado (o espaço pode
  # ser parte da senha).
  def credenciais
    @credenciais ||= begin
      permitidas = params.permit(*campos_do_fornecedor.pluck(:nome))
      campos_do_fornecedor.to_h do |campo|
        valor = permitidas[campo[:nome]].to_s
        [campo[:nome], campo[:segredo] ? valor : valor.strip]
      end
    end
  end

  def render_acesso_incompleto(campo)
    render json: { error: I18n.t('autonomia.contratados.acesso_incompleto'), code: 'acesso_incompleto', campo: campo },
           status: :unprocessable_entity
  end
end
