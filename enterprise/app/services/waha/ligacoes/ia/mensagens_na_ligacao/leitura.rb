# A foto, o arquivo ou o áudio que o cliente mandou na ligação e que ainda está sendo lido (#3711): a leitura do
# documento leva até ~20 s (Voz::DocumentoNaLigacao). Enquanto isso, a Ponte espera como espera uma ferramenta: o mesmo
# vigia (EsperaDaFerramenta#lembrar_a_espera) dá a fala aos ~3,5 s de linha calada e avisa uma vez quando passa da
# JANELA, com os textos daqui. A frase dita é sempre do modelo; estes textos são orientação, e nenhum diz que ela é uma
# IA nem fala em sistema ou leitura.
module Waha::Ligacoes::Ia::MensagensNaLigacao::Leitura
  # Uma foto comum se lê em ~2 s; o documento, até ~20 s. Passou disto, ela avisa uma vez que está demorando.
  JANELA = 10
  SEM_JARGAO = 'Não diga o que é nem nada do que tem nele, e não peça para mandar de novo. Sem falar em sistema, leitura, ' \
               'carregando ou processando. Não chame nenhuma ferramenta agora.'.freeze
  # Vai como contexto (dado) na hora em que chega: se o cliente pergunta "chegou?", ela sabe, mesmo falando alguém.
  CHEGANDO = 'O cliente acabou de mandar %<o_que>s no WhatsApp, durante esta ligação. Você ainda está abrindo para ' \
             'ver; o que tem nele chega daqui a pouco. Se ele perguntar, diga que chegou e que está vendo.'.freeze
  # A fala na hora, com todos calados.
  CHEGOU = 'Agora, uma vez só: o cliente acabou de mandar %<o_que>s no WhatsApp e você está abrindo para ver. Diga, numa ' \
           'frase curta e com as suas palavras, que chegou e que vai dar uma olhada (por exemplo: "chegou, deixa eu ver ' \
           "aqui\"). #{SEM_JARGAO}".freeze
  ESPERA = [
    'Você ainda está vendo o que o cliente mandou no WhatsApp. Se ainda não disse que chegou, diga que chegou e que está ' \
    'vendo; se já disse, diga numa frase curta e com outras palavras que está terminando de ver. ' + SEM_JARGAO,
    'Você continua vendo o que o cliente mandou. Numa frase curta e com palavras diferentes das que já usou, diga que ' \
    "segue olhando. #{SEM_JARGAO}"
  ].freeze
  JANELA_PASSOU = 'Está levando mais que o normal para abrir o que o cliente mandou. Diga, numa frase curta e natural, que ' \
                  'está demorando um pouquinho para abrir aí e que já vê, sem prometer tempo e sem culpar ninguém. ' \
                  "#{SEM_JARGAO}".freeze
  DEPOIS_DA_JANELA = [
    'Ainda abrindo o que o cliente mandou. Se falta saber algo dele para o próximo passo e não depende do que ele mandou, ' \
    "pergunte agora, numa frase curta; se não, diga com outras palavras que segue aí com ele. #{SEM_JARGAO}",
    "Ainda abrindo. Diga, numa frase curta e com palavras que ainda não usou, que segue aí com ele. #{SEM_JARGAO}"
  ].freeze

  # A espera da leitura, com o que o vigia da espera usa de uma ferramenta pendente (desde, janela, janela_avisada,
  # lembretes, falas). `avisada`: a agente já recebeu a orientação de dizer que chegou (uma vez por sequência de fotos).
  Espera = Struct.new(:desde, :janela, :janela_avisada, :lembretes, :avisada, keyword_init: true) do
    def self.comecar(desde)
      new(desde: desde, janela: Waha::Ligacoes::Ia::MensagensNaLigacao::Leitura::JANELA, janela_avisada: false,
          lembretes: 0, avisada: false)
    end

    def falas = Waha::Ligacoes::Ia::MensagensNaLigacao::Leitura
  end
end
