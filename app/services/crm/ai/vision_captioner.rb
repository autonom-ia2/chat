module Crm
  module Ai
    # Produces a short Portuguese caption for an image attachment using the
    # Responses API with multimodal input (input_text + input_image as a
    # base64 data URL). Result is cached at `attachment.meta['ai_caption']`.
    #
    # A descrição fica gravada no anexo e todas as IAs a leem (CRM, agentes, memória, copiloto, voz), então dado
    # sensível não entra nela (#3700): de um documento ou cartão, o tipo e o que dá para fazer com ele, nunca o
    # número inteiro. O pedido diz isso ao modelo, e Crm::Ai::NumerosSensiveis tira o número de cartão ou de CPF que
    # escapar. Os campos que a venda precisa ler (CPF, placa, CEP) vêm da leitura de documento com campos, não daqui.
    class VisionCaptioner
      INSTRUCTIONS = 'Você descreve imagens enviadas em conversas de atendimento ao cliente de forma objetiva e curta. ' \
                     'A descrição fica gravada e outros sistemas a leem: dado pessoal sensível nunca entra nela.'.freeze
      PROMPT = 'Descreva em uma frase curta, em português, o que aparece nesta imagem. Inclua o texto visível que ajuda ' \
               'a entender o que o cliente quer (produto, valor, data, endereço, placa, mensagem de erro). ' \
               'Se for um documento ou cartão, diga qual é (CNH, RG, CPF, documento do carro, comprovante de ' \
               'endereço, boleto, cartão de crédito) e o que dá para ler nele, sem copiar os números: de cartão de ' \
               'crédito ou débito, a bandeira e só os quatro últimos dígitos ("cartão Visa final 1234"), nunca o ' \
               'número inteiro, o código de segurança nem a validade; de CPF, RG, ' \
               'CNH, RENAVAM, chassi ou conta bancária, só os dois últimos dígitos ("CPF terminado em 09"); de boleto ' \
               'ou Pix, o valor e o vencimento, sem o código de barras, a linha digitável nem a chave. Senha ou código ' \
               'de acesso nunca entra. Não invente conteúdo que não esteja na imagem.'.freeze

      def initialize(client:)
        @client = client
      end

      def caption(attachment)
        data_url = to_data_url(attachment)
        return if data_url.blank?

        response = @client.create(
          model: Config::VISION_MODEL,
          instructions: INSTRUCTIONS,
          input: [
            {
              role: 'user',
              content: [
                { type: 'input_text', text: PROMPT },
                { type: 'input_image', image_url: data_url }
              ]
            }
          ],
          reasoning_effort: Config::VISION_REASONING_EFFORT
        )
        NumerosSensiveis.ocultar(response[:text].to_s.strip, cpf: true)
      end

      private

      def to_data_url(attachment)
        blob = attachment.file&.blob
        return if blob.blank?
        return if blob.byte_size > Config::IMAGE_BYTE_LIMIT

        "data:#{blob.content_type};base64,#{Base64.strict_encode64(blob.download)}"
      end
    end
  end
end
