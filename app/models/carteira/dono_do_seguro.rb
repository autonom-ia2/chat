# De quem é o seguro (#4030): o CPF ou o CNPJ do segurado, guardado no próprio seguro quando a fonte dele o traz escrito (o
# PDF da apólice, o conector). Não sai da ficha: a pessoa da ficha pode ter mudado de CPF, e quando duas fichas são juntadas
# os seguros das duas ficam na mesma. A apólice nova que a pessoa escreve na renovação também nasce sem ele: o segurado pode
# ter mudado. Ele sai quando o PDF é tirado do seguro (Carteira::Pdf#tirar) e quando o número muda para o de outra apólice
# (Carteira::Corrigir, Carteira::Pdf::Aceitar). Nulo é "não se sabe", e quem mostra seguro ao cliente não pode adivinhar.
#
# Fica na forma de comparação (Relacionamentos::NumeroDeDocumento#canonico), com a mesma cifra determinística de
# Relacionamentos::Documento quando a instalação tem as chaves. Nunca aparece em `inspect`, no JSON padrão do model nem em
# mensagem de validação.
module Carteira::DonoDoSeguro
  extend ActiveSupport::Concern

  COFRE = 'carteira/dono_do_seguro'.freeze

  included do
    # TODO: Remove guard once encryption keys become mandatory (target 3-4 releases out).
    encrypts :dono_documento, deterministic: true if Chatwoot.encryption_configured?
    self.filter_attributes += [:dono_documento]

    validate :dono_documento_que_confere, if: :will_save_change_to_dono_documento?
  end

  # O documento como a coluna guarda, ou nil quando ele falta ou não confere.
  def self.canonico(documento)
    numero = Relacionamentos::NumeroDeDocumento.new(documento)
    numero.canonico if numero.valido?
  end

  # O dono que um PDF guardado no seguro diz, ou nil. Só vale quando o PDF traz o número deste seguro: pode ser o PDF de outra
  # apólice, guardado por engano, e aí o documento dele é de outra pessoa. lidos: { nome do leitor => valor }.
  def self.do_pdf(apolice, lidos)
    chave = Carteira::Chave.numero(lidos['numero'])
    canonico(lidos['segurado_documento']) if chave.present? && chave == apolice.numero_chave
  end

  # O dono guardado fora da coluna dele, para o "Desfazer" devolver (Carteira::Pdf::Conferencia, Carteira::Trazer::Pdfs::SegurosDoLote).
  # Sai cifrado também na instalação sem as chaves do banco. `abrir` devolve nil quando não dá mais para ler.
  def self.lacrar(documento) = documento && cofre.encrypt_and_sign(documento)

  def self.abrir(lacrado)
    lacrado && cofre.decrypt_and_verify(lacrado)
  rescue ActiveSupport::MessageEncryptor::InvalidMessage
    nil
  end

  def self.cofre
    ActiveSupport::MessageEncryptor.new(Rails.application.key_generator.generate_key(COFRE, ActiveSupport::MessageEncryptor.key_len))
  end
  private_class_method :cofre

  def serializable_hash(options = nil)
    opcoes = options.to_h
    super(opcoes.merge(except: Array(opcoes[:except]) + [:dono_documento]))
  end

  private

  def dono_documento_que_confere
    return if dono_documento.nil?

    numero = Relacionamentos::NumeroDeDocumento.guardado(dono_documento)
    errors.add(:dono_documento, :invalid) unless numero.valido? && numero.canonico == dono_documento
  end
end
