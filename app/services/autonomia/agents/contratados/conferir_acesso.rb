# Confere o acesso do corretor no fornecedor do modelo (#3211; por fornecedor desde o #3273: a conferência e os campos
# saem de `Seguradoras::Fornecedores`) e grava no acesso do agente contratado SÓ o acesso que o fornecedor aceitou. Nunca
# levanta o erro do cliente: o que volta é o resultado da conferência.
#
# A CONFERÊNCIA QUE NÃO DEU CERTO NÃO GRAVA NADA (recusada, sem resposta ou pedido que o fornecedor não aceitou): o
# acesso que já funcionava (credenciais, estado, capacidades e a data da conferência) fica como estava, e sem acesso
# gravado nenhuma linha nasce. É o que a tela promete ("Nada foi guardado"): uma tentativa errada ao trocar o login não
# derruba o agente que já atende com o login antigo.
class Autonomia::Agents::Contratados::ConferirAcesso
  # O estado de quem não tem acesso conferido (o `show` do controller o devolve sem linha): o do contrato dos
  # fornecedores.
  ESTADO_PADRAO = Autonomia::Seguradoras::Fornecedores::NAO_CONFERIDO

  # `credenciais`: os campos do fornecedor (`Fornecedores.campos`), por nome (`login:`, `senha:` na Universal).
  # `comissao_percentual`: gravada só quando vem (a coluna nasce com o fornecedor que a usa).
  def initialize(agent:, comissao_percentual: nil, **credenciais)
    @agent = agent
    @comissao_percentual = comissao_percentual
    @credenciais = credenciais.transform_keys(&:to_s)
    @fornecedor = Autonomia::Seguradoras::Fornecedores.do_modelo(Autonomia::Agents::Contratados.marca(agent)['modelo'])
  end

  # -> AcessoDaSeguradora: a linha gravada, quando o fornecedor aceitou o acesso; senão, o resultado desta tentativa, sem
  # gravar (e sem as credenciais dentro). O fornecedor é chamado uma vez só.
  def call
    conferido = resultado
    return tentativa_sem_gravar(conferido) unless conferido[:estado] == 'ok'

    gravar_aceito!(conferido)
  end

  private

  # Dois pedidos ao mesmo tempo no primeiro cadastro do agente: o segundo INSERT bate no índice único (ou, se o outro já
  # gravou antes da validação, na de unicidade do model); relê a linha que o outro gravou e grava por cima (o último a
  # conferir vale), sem 500.
  def gravar_aceito!(conferido)
    gravar!(conferido)
  rescue ActiveRecord::RecordNotUnique
    gravar!(conferido)
  rescue ActiveRecord::RecordInvalid => e
    raise unless e.record.errors.of_kind?(:autonomia_agent_id, :taken)

    gravar!(conferido)
  end

  def tentativa_sem_gravar(conferido)
    Autonomia::Agents::AcessoDaSeguradora.new(account_id: @agent.account_id, autonomia_agent_id: @agent.id, seguradora: @fornecedor, **conferido)
  end

  def gravar!(conferido)
    acesso = Autonomia::Agents::AcessoDaSeguradora.find_or_initialize_by(autonomia_agent_id: @agent.id)
    acesso.account_id = @agent.account_id
    acesso.seguradora = @fornecedor
    Autonomia::Seguradoras::Fornecedores.campos(@fornecedor).each do |campo|
      acesso.public_send("#{campo[:coluna]}=", @credenciais.fetch(campo[:nome]))
    end
    acesso.comissao_percentual = @comissao_percentual if @comissao_percentual
    acesso.assign_attributes(conferido)
    acesso.save!
    acesso
  end

  def resultado
    conferencia = Autonomia::Seguradoras::Fornecedores.conferencia(@fornecedor)
    conferencia.new(@credenciais).call.merge(conferido_em: Time.current)
  end
end
