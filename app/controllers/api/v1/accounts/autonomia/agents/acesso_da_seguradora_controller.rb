# #3211 — o login do corretor na seguradora do agente contratado (`Autonomia::Agents::AcessoDaSeguradora`).
#
# GET   .../agents/:agent_id/acesso_da_seguradora                  -> o `payload_publico`, ou { estado: 'nao_conferido' }
#                                                                     enquanto ninguém gravou o login.
# POST  .../agents/:agent_id/acesso_da_seguradora { login, senha } -> confere na hora no fornecedor do modelo
#                                                                     (`Contratados::ConferirAcesso`) e devolve o
#                                                                     `payload_publico` (200 também com o login recusado,
#                                                                     que não grava nada: o acesso anterior fica).
#                                                                     Os campos são os do fornecedor do modelo
#                                                                     (`Seguradoras::Fornecedores.campos`; Universal:
#                                                                     login e senha; Justos: broker_id e cnpj, este só
#                                                                     com letras maiúsculas e dígitos); outro parâmetro é ignorado. No
#                                                                     fornecedor com comissão (a Justos, #3273), aceita
#                                                                     `comissao_percentual` opcional, conferido na faixa
#                                                                     ANTES de chamar o fornecedor.
# PATCH .../agents/:agent_id/acesso_da_seguradora { comissao_percentual } -> #3273: troca só a comissão do acesso já
#                                                                     gravado, sem chamar o fornecedor. Não existe PUT
#                                                                     (rota explícita em `config/routes.rb`).
# A resposta nunca traz a senha nem o login inteiro, só a dica (R5); os dois saem filtrados do log do Rails e do Sentry
# (`filter_parameter_logging.rb`, `SentryHttpAuthScrubber`), e o Guia não grava o login nem a comissão (só na tela,
# `AcessoDaSeguradora::SO_NA_TELA_DO_GUIA`). A conferência cabe no prazo da requisição (`Universal::Cliente::LEITURA`):
# seguradora sem resposta vira `nao_conferido`/`indisponivel`, nunca 5xx. Agente de outra conta, de sistema ou que não é contratado:
# 404. Ler pede `autonomia_view`. Gravar é credencial de integração, que não se delega por função (CLAUDE.md, funções
# personalizadas): só o administrador, como as conexões e os tokens. A comissão é financeiro, que também não se delega:
# só o administrador a grava e só ele a vê (`payload_publico(administrador: true)`).
class Api::V1::Accounts::Autonomia::Agents::AcessoDaSeguradoraController < Api::V1::Accounts::Autonomia::BaseController
  include ::Autonomia::DadosDoContratado

  CAMPO_DA_COMISSAO = 'comissao_percentual'.freeze

  before_action :buscar_contratado
  before_action :somente_administrador, only: [:create, :update]

  def show
    acesso = @agent.acesso_da_seguradora
    render json: acesso&.payload_publico(administrador: Current.account_user&.administrator?) ||
                 { estado: ::Autonomia::Agents::Contratados::ConferirAcesso::ESTADO_PADRAO }
  end

  def create
    recusar_modelo_indisponivel!
    vazio = campos_do_fornecedor.find { |campo| credenciais[campo[:nome]].blank? }
    return render_acesso_incompleto(vazio[:nome]) if vazio

    acesso = ::Autonomia::Agents::Contratados::ConferirAcesso.new(
      agent: @agent, comissao_percentual: comissao_do_cadastro, **credenciais.transform_keys(&:to_sym)
    ).call
    render json: acesso.payload_publico(administrador: true)
  end

  # Só a comissão, no acesso que o fornecedor já aceitou. Fornecedor sem comissão (a Universal): `indisponivel`.
  def update
    recusar_modelo_indisponivel!
    raise ::Autonomia::Agents::Contratados::Contratar::Recusado, 'indisponivel' if regra_da_comissao.nil?

    acesso = @agent.acesso_da_seguradora
    raise ::Autonomia::Agents::Contratados::Contratar::Recusado.new('acesso_pendente', campo: CAMPO_DA_COMISSAO) if acesso.nil?

    acesso.update!(comissao_percentual: comissao_pedida!)
    render json: acesso.payload_publico(administrador: true)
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

  def fornecedor
    @fornecedor ||= ::Autonomia::Seguradoras::Fornecedores.do_modelo(::Autonomia::Agents::Contratados.marca(@agent)['modelo'])
  end

  def campos_do_fornecedor
    @campos_do_fornecedor ||= ::Autonomia::Seguradoras::Fornecedores.campos(fornecedor)
  end

  # `{ faixa:, padrao: }` do fornecedor do modelo, ou nil (a Universal não tem comissão).
  def regra_da_comissao
    ::Autonomia::Seguradoras::Fornecedores.comissao(fornecedor)
  end

  # Só os campos do fornecedor, por nome: sem os espaços das pontas; o campo `segredo` como foi digitado (o espaço pode
  # ser parte da senha); o campo `alfanumerico` (o CNPJ da Justos) só com letras maiúsculas e dígitos, como a
  # conferência o manda (`String#delete` com conjunto de caracteres, não regex).
  def credenciais
    @credenciais ||= begin
      permitidas = params.permit(*campos_do_fornecedor.pluck(:nome))
      campos_do_fornecedor.to_h { |campo| [campo[:nome], valor_do_campo(campo, permitidas[campo[:nome]].to_s)] }
    end
  end

  def valor_do_campo(campo, valor)
    return valor if campo[:segredo]
    return valor.upcase.delete('^A-Z0-9') if campo[:alfanumerico]

    valor.strip
  end

  # O cadastro aceita a comissão só no fornecedor que tem comissão (no outro, ela é ignorada como qualquer parâmetro que
  # não é dele). Ausente: nil, e o `ConferirAcesso` não a toca (fica a gravada, ou o padrão do fornecedor).
  def comissao_do_cadastro
    return if regra_da_comissao.nil? || params[CAMPO_DA_COMISSAO].blank?

    comissao_pedida!
  end

  # Pontos percentuais inteiros dentro da faixa do fornecedor; o resto (ausente, fração, texto, fora da faixa) é recusado
  # com o campo, sem chamar o fornecedor.
  def comissao_pedida!
    valor = params[CAMPO_DA_COMISSAO]
    numero = valor.is_a?(Integer) ? valor : Integer(valor.to_s, 10, exception: false)
    return numero if numero && regra_da_comissao[:faixa].cover?(numero)

    raise ::Autonomia::Agents::Contratados::Contratar::Recusado.new('comissao_fora_da_faixa', campo: CAMPO_DA_COMISSAO)
  end

  def render_acesso_incompleto(campo)
    render json: { error: I18n.t('autonomia.contratados.acesso_incompleto'), code: 'acesso_incompleto', campo: campo },
           status: :unprocessable_entity
  end
end
