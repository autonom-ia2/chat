# O trabalho do primeiro acesso fora da requisição (#4087, `Crm::Ai::InteractiveOperation`): ler a empresa leva até 10 s
# e a IA pode levar mais, e o rack-timeout de produção corta em 15. A tela pede uma etapa por vez e busca o resultado em
# GET ai_requests/:id.
#
#   empresa   {}, { site: }, { cnpj: } ou { conta: 'o que a empresa faz' }  => { situacao:, achadas: [...] }
#   montar    {}                                                            => a conta montada (`Montagem::Retrato`)
#   corrigir  { pedido: }                                                   => a conta montada, com `fala` e `mudou`
#   ensaiar   {}                                                            => { falas: [{ pergunta, resposta }] }
module Onboarding::Montagem::NaFila
  OPERACAO = 'primeiros_passos'.freeze
  ETAPAS = %w[empresa montar corrigir ensaiar].freeze
  FLAG = 'primeiros_passos_conversados'.freeze

  module_function

  def liberada?(account, account_user)
    account.feature_enabled?(FLAG) && account_user&.administrator? == true
  end

  def autorizar!(contexto)
    raise Pundit::NotAuthorizedError unless liberada?(*contexto.values_at(:account, :account_user))
  end

  def executar(contexto, inputs)
    etapa = inputs.fetch(:etapa)
    raise ArgumentError, 'etapa' unless ETAPAS.include?(etapa)

    Etapas.new(contexto, inputs).public_send(etapa)
  end

  class Etapas
    def initialize(contexto, inputs)
      @account, @user = contexto.values_at(:account, :user)
      @inputs = inputs
      @ficha = Onboarding::Montagem::Ficha.new(@account)
    end

    def empresa
      return contada if @inputs[:conta].present?

      resultado = Onboarding::Empresa::Descoberta.new(nome: @account.name, email: @user.email, pessoa: @user.name,
                                                      resposta: @inputs.slice(:site, :cnpj)).perform
      clara = resultado.achadas.first if resultado.situacao == :clara
      @ficha.guardar_empresa(clara.to_h) if clara
      { situacao: resultado.situacao, achadas: resultado.achadas.map { |achada| Onboarding::Montagem::Retrato.empresa(achada.to_h) } }
    end

    def montar
      proposta = Onboarding::Montagem::Proposta.new(account: @account, empresa: @ficha.empresa).perform
      gravar(proposta)
    end

    def corrigir
      resultado = Onboarding::Montagem::Proposta.new(account: @account, empresa: @ficha.empresa, atual: @ficha.proposta)
                                                .corrigir(@inputs[:pedido])
      gravar(resultado['proposta']) if resultado['mudou']
      retrato.merge(fala: resultado['fala'], mudou: resultado['mudou'])
    end

    def ensaiar
      agente = Onboarding::Montagem::Montador.montado(@account).agente
      perguntas = @ficha.proposta.to_h['perguntas']
      { falas: agente && perguntas ? Onboarding::Montagem::Ensaio.new(agente: agente, perguntas: perguntas).perform : [] }
    end

    private

    # A pessoa disse com as palavras dela o que a empresa faz: não há o que procurar.
    def contada
      dados = { 'nome' => @account.name, 'conta' => @inputs[:conta].to_s.strip.first(Onboarding::Montagem::Proposta::PEDIDO_MAXIMO) }
      @ficha.guardar_empresa(dados)
      { situacao: :clara, achadas: [Onboarding::Montagem::Retrato.empresa(dados)] }
    end

    def gravar(proposta)
      Onboarding::Montagem::Montador.new(account: @account, user: @user, empresa: @ficha.empresa, proposta: proposta).perform
      @ficha.guardar_proposta(proposta)
      retrato
    end

    def retrato
      Onboarding::Montagem::Retrato.new(@account.reload).to_h
    end
  end
end
