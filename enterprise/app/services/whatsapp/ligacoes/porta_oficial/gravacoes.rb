# As gravações que esperam na porta oficial (#3759): a lista, o arquivo e a confirmação, que apaga a cópia da porta.
# `gravacao` e `confirmar_gravacao` são os mesmos do Waha::Ligacoes::Motor. Nada aqui derruba a porta para as ligações
# (SaudeDaPorta): um arquivo que demora a baixar não quer dizer que ela parou de atender.
module Whatsapp::Ligacoes::PortaOficial::Gravacoes
  SHA256 = 'X-C2Y-Recording-Sha256'.freeze

  # Vazia também quando a porta ainda é a que não grava (404).
  def gravacoes
    @fora_da_ligacao = true
    Array(pedir(Net::HTTP::Get, '/gravacoes', aceita: [404]).to_h['recordings'])
  end

  # Escreve o arquivo em `destino`, em pedaços, e devolve o sha256 anunciado pela porta.
  def gravacao(call_id, destino)
    @fora_da_ligacao = true
    conversar(caminho_da_gravacao(call_id)) do |http, uri|
      resposta = http.request(montar(Net::HTTP::Get, uri, nil)) do |chegando|
        next ler(chegando, []) unless chegando.is_a?(Net::HTTPSuccess)

        chegando.read_body { |pedaco| destino.write(pedaco) }
      end
      resposta[SHA256]
    end
  end

  # 404: a porta já não tem nada desta ligação (a confirmação anterior chegou e a resposta se perdeu).
  def confirmar_gravacao(call_id, sha256)
    @fora_da_ligacao = true
    consulta = "?#{URI.encode_www_form(sha256: sha256)}" if sha256.present?
    pedir(Net::HTTP::Delete, "#{caminho_da_gravacao(call_id)}#{consulta}", aceita: [204, 404])
  end

  private

  def caminho_da_gravacao(call_id)
    "/pernas/#{caminho(call_id)}/gravacao"
  end
end
