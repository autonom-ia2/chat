# O Guia abrindo uma explicação da lista que recebe em toda pergunta (`Guide::Explicacoes`, #4082). Quem escolhe é o
# modelo, pelo título: a busca deixou de ser quem decide o que ele pode saber.
class Autonomia::Agents::Tools::Native::GuiaExplicacao < Autonomia::Agents::Tools::Native::Base
  # Abaixo do teto da saída de uma ferramenta (8.000), com folga para o aviso das partes.
  PARTE = 7_500

  class << self
    # #2918: LÊ (lê o manual). Nas rodadas das prontas, a que escreve roda uma vez por turno.
    def escreve? = false

    def slug = 'abrir_explicacao'

    # #861 — o que pode ir para o registro de diagnóstico, com valor.
    def args_registraveis = %w[numero parte]

    def description
      'Traz o texto de uma explicação da lista TODAS AS EXPLICAÇÕES DA PLATAFORMA: onde fica, a rota da tela, os passos, ' \
        'os cuidados e quem pode. Os passos são o caminho da pessoa na tela; o que existe como ação, você mesmo faz com ' \
        'executar_acao. Para ler várias, uma chamada por número, todas juntas.'
    end

    def params
      [{ 'name' => 'numero', 'type' => 'integer', 'description' => 'O número dela na lista.' },
       { 'name' => 'parte', 'type' => 'integer', 'required' => false, 'description' => 'Só nas compridas: 2 para o resto do texto.' }]
    end
  end

  def call
    return 'Não consigo abrir a explicação agora porque não sei qual é a conta.' if @operador.nil?

    explicacao = @operador.explicacoes.achar(@params['numero'])
    return "Não há explicação de número #{@params['numero']} na lista desta conta." if explicacao.nil?

    partes = (explicacao.texto.length.to_f / PARTE).ceil
    parte = @params['parte'].to_i.clamp(1, partes)
    return "A explicação #{explicacao.numero} já veio nesta pergunta, acima." unless @operador.explicacao_aberta(explicacao, parte)

    texto = explicacao.texto[(parte - 1) * PARTE, PARTE]
    parte < partes ? "#{texto}\n[parte #{parte} de #{partes}]" : texto
  end
end
