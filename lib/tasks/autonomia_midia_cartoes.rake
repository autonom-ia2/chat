# Esconde o número de cartão (e, na descrição, o de CPF) que a visão gravou nos anexos antes do #3700.
#   bundle exec rails autonomia:midia:ocultar_cartoes             # só conta: quantos anexos têm número
#   APLICAR=1 bundle exec rails autonomia:midia:ocultar_cartoes   # troca o número pelo aviso (escrita no banco: OK do Rodrigo)
namespace :autonomia do
  namespace :midia do
    desc 'Esconde número de cartão e CPF gravados na descrição de imagem dos anexos (#3700)'
    task ocultar_cartoes: :environment do
      aplicar = ENV['APLICAR'] == '1'
      contagem = Crm::Ai::NumerosSensiveis.ocultar_gravados(aplicar: aplicar)
      acao = aplicar ? 'escondidos' : 'a esconder (rode com APLICAR=1)'
      puts "[midia:ocultar_cartoes] anexos lidos: #{contagem[:lidos]}; com número #{acao}: #{contagem[:com_numero]}"
    end
  end
end
