require 'rails_helper'

# As perguntas prontas do lado da tela (#4012): a leitura só anota, o que é do dono nunca some e nada é publicado sem ele.
RSpec.describe Instagram::Portas::Perguntas do
  subject(:perguntas) { described_class.new(inbox) }

  let(:account) { create(:account) }
  let(:inbox) { create(:channel_instagram, account: account).inbox }
  let(:cliente) { instance_double(Instagram::PerguntasClient) }
  let(:do_dono) { [{ 'locale' => 'default', 'call_to_actions' => [{ 'question' => 'Onde fica a loja?', 'payload' => 'LOJA' }] }] }
  let(:nossas) { Instagram::Portas::Grupos.de(['Tem vaga?']) }
  let(:job) { Instagram::Portas::PublicarPerguntasJob }

  before { allow(Instagram::PerguntasClient).to receive(:new).and_return(cliente) }

  def resultado(sucesso: true, data: nil, code: nil, http: 200)
    Meta::AdsGraphClient::Result.new(ok: sucesso, http_code: http, data: data, error_code: code)
  end

  def no_instagram(grupos)
    allow(cliente).to receive(:ler).and_return(resultado(data: { 'data' => grupos }))
  end

  def porta_em(estado, **campos)
    create(:instagram_porta, account: account, inbox: inbox, estado: estado, **campos.reverse_merge(updated_at: 1.hour.ago))
  end

  describe '#conferir!' do
    it 'guarda o que o dono já tinha, sem publicar nada', :aggregate_failures do
      no_instagram(do_dono)

      expect { expect(perguntas.conferir!).to eq('ok') }.not_to have_enqueued_job(job)
      expect(perguntas.porta).to have_attributes(estado: 'rascunho', antes: do_dono, perguntas: [])
      expect(perguntas.no_instagram).to eq(['Onde fica a loja?'])
    end

    it 'o Instagram não respondeu ou veio num formato estranho: não diz que não há perguntas', :aggregate_failures do
      [resultado(sucesso: false, http: 500), resultado(data: { 'data' => 'x' })].each do |resposta|
        allow(cliente).to receive(:ler).and_return(resposta)

        expect(perguntas.conferir!).to eq('falhou')
        expect(Instagram::Porta.where(inbox: inbox)).to be_empty
      end
    end

    it 'com o login caído, não chama a Meta' do
      inbox.channel.prompt_reauthorization!
      allow(cliente).to receive(:ler)

      expect(perguntas.conferir!).to eq('entrar')
      expect(cliente).not_to have_received(:ler)
    end

    it 'a tela aberta de novo em seguida não gasta outra chamada' do
      allow(Rails).to receive(:cache).and_return(ActiveSupport::Cache::MemoryStore.new)
      no_instagram(do_dono)

      2.times { described_class.new(inbox).conferir! }

      expect(cliente).to have_received(:ler).once
    end

    it 'trocaram por fora: conta, guarda as de lá e não desfaz', :aggregate_failures do
      porta_em('publicada', perguntas: ['Tem vaga?'])
      no_instagram(do_dono)

      expect { perguntas.conferir! }.not_to have_enqueued_job(job)
      expect(perguntas.porta).to have_attributes(estado: 'mudou_fora', antes: do_dono, perguntas: ['Tem vaga?'])
    end

    it 'acabou de publicar: a leitura atrasada da Meta não vira aviso' do
      porta_em('publicada', perguntas: ['Tem vaga?'], antes: do_dono, updated_at: 1.minute.ago)

      [do_dono, Instagram::Portas::Grupos.de(['Outra nossa?']), []].each do |de_antes|
        no_instagram(de_antes)
        expect { described_class.new(inbox).conferir! }.not_to(change { perguntas.porta.reload.estado })
      end
    end

    it 'acabou de publicar e trocaram por fora: uma lista que nunca vimos não é leitura atrasada' do
      porta_em('publicada', perguntas: ['Tem vaga?'], antes: [], updated_at: 1.minute.ago)
      no_instagram(do_dono)

      expect { perguntas.conferir! }.to change { perguntas.porta.reload.estado }.to('mudou_fora')
    end

    it 'apagaram por fora: fora do Instagram; voltaram as nossas: no ar de novo', :aggregate_failures do
      porta = porta_em('publicada', perguntas: ['Tem vaga?'])
      no_instagram([])
      perguntas.conferir!
      expect(porta.reload.estado).to eq('retirada')

      porta.update!(estado: 'mudou_fora')
      no_instagram(nossas)
      described_class.new(inbox).conferir!
      expect(porta.reload.estado).to eq('publicada')
    end

    it 'o que ficou parado no meio volta para a fila, uma vez', :aggregate_failures do
      no_instagram([])
      porta = porta_em('falhou', perguntas: ['Tem vaga?'])
      expect { perguntas.conferir! }.to have_enqueued_job(job).with(porta.id, tentativa: job::ESPERAS.size)

      porta.update!(updated_at: Time.current)
      expect { described_class.new(inbox).conferir! }.not_to have_enqueued_job(job)
    end

    it 'a que parou no login volta para a fila assim que entram de novo' do
      no_instagram([])
      porta = porta_em('falhou', perguntas: ['Tem vaga?'], erro_codigo: 'login', updated_at: Time.current)

      expect { perguntas.conferir! }.to have_enqueued_job(job).with(porta.id, tentativa: job::ESPERAS.size)
    end
  end

  describe '#publicar!' do
    it 'guarda as preenchidas, limpas e sem repetir, e põe na fila', :aggregate_failures do
      expect { perguntas.publicar!([' Tem  vaga? ', '', 'Tem vaga?', 'Quanto custa?']) }.to have_enqueued_job(job)
      expect(perguntas.porta.reload).to have_attributes(estado: 'publicando', perguntas: ['Tem vaga?', 'Quanto custa?'])
    end

    it 'recusa lista vazia, comprida demais ou sem texto, sem pôr na fila nem mudar o que estava guardado', :aggregate_failures do
      porta = porta_em('publicada', perguntas: ['Tem vaga?'])

      [[], nil, [' '], ['a' * 81], [false, 123], ['Quanto custa?', 123]].each do |lista|
        # Cada pedido da tela é um objeto novo.
        pedido = described_class.new(inbox)
        expect { expect { pedido.publicar!(lista) }.to raise_error(ActiveRecord::RecordInvalid) }.not_to have_enqueued_job(job)
        expect(porta.reload).to have_attributes(estado: 'publicada', perguntas: ['Tem vaga?'])
      end
    end
  end

  describe '#ficar!' do
    it 'as do dono ficam, mesmo compridas, sem escrever no Instagram', :aggregate_failures do
      compridas = Instagram::Portas::Grupos.de(['a' * 90])
      porta_em('rascunho', antes: compridas)

      expect { expect(perguntas.ficar!).to be(true) }.not_to have_enqueued_job(job)
      expect(perguntas.porta.reload).to have_attributes(estado: 'publicada', perguntas: ['a' * 90])
    end

    it 'as que estavam aqui viram o outro conjunto' do
      porta_em('mudou_fora', perguntas: ['Tem vaga?'], antes: do_dono)
      perguntas.ficar!

      expect(perguntas.porta.reload.perguntas).to eq(['Onde fica a loja?'])
      expect(perguntas.de_antes).to eq(['Tem vaga?'])
    end

    it 'sem nada para escolher, não muda' do
      porta_em('publicada', perguntas: ['Tem vaga?'], antes: do_dono)

      expect(perguntas.ficar!).to be(false)
    end
  end

  describe '#retirar!' do
    let(:lidas) { resultado(data: { 'data' => nossas }) }

    before do
      porta_em('publicada', perguntas: ['Tem vaga?'])
      no_instagram(nossas)
    end

    it 'trocaram por fora: não apaga o que o dono não viu', :aggregate_failures do
      no_instagram(do_dono)
      allow(cliente).to receive(:apagar)

      expect(perguntas.retirar!).to eq('mudaram')
      expect(cliente).not_to have_received(:apagar)
    end

    it 'logo depois de publicar, a leitura atrasada não conta como troca', :aggregate_failures do
      perguntas.porta.update!(antes: do_dono, updated_at: Time.current)
      no_instagram(do_dono)
      allow(cliente).to receive(:apagar).and_return(resultado(data: { 'success' => true }))

      expect(perguntas.retirar!).to eq('saiu')
      expect(perguntas.porta.estado).to eq('retirada')
    end

    it 'logo depois de publicar, uma lista que nunca vimos é troca: não apaga', :aggregate_failures do
      perguntas.porta.update!(antes: [], updated_at: Time.current)
      no_instagram(do_dono)
      allow(cliente).to receive(:apagar)

      expect(perguntas.retirar!(vistas: ['Tem vaga?'])).to eq('mudaram')
      expect(cliente).not_to have_received(:apagar)
    end

    it 'outra aba publicou outras enquanto a pessoa confirmava: não apaga', :aggregate_failures do
      allow(cliente).to receive(:apagar)

      [1.hour.ago, Time.current].each do |quando|
        perguntas.porta.update!(updated_at: quando)
        expect(perguntas.retirar!(vistas: ['As de antes?'])).to eq('mudaram')
      end
      expect(cliente).not_to have_received(:apagar)
    end

    it 'sem conseguir ler, não apaga', :aggregate_failures do
      allow(cliente).to receive(:ler).and_return(resultado(sucesso: false, http: 500))
      allow(cliente).to receive(:apagar)

      expect(perguntas.retirar!).to eq('nao_vimos')
      expect(cliente).not_to have_received(:apagar)
    end

    it 'o Instagram confirmou: saiu, sem reler, e as perguntas ficam guardadas', :aggregate_failures do
      allow(cliente).to receive(:apagar).and_return(resultado(data: { 'success' => true }))

      expect(perguntas.retirar!).to eq('saiu')
      expect(perguntas.porta.reload).to have_attributes(estado: 'retirada', perguntas: ['Tem vaga?'])
      expect(cliente).to have_received(:ler).once
    end

    describe 'com o prazo estourado' do
      before { allow(cliente).to receive(:apagar).and_return(resultado(sucesso: false, http: nil)) }

      it 'e a releitura as encontra: continuam lá', :aggregate_failures do
        expect(perguntas.retirar!).to eq('continuam')
        expect(perguntas.porta.reload.estado).to eq('publicada')
      end

      it 'e a releitura não as encontra: saíram', :aggregate_failures do
        allow(cliente).to receive(:ler).and_return(lidas, resultado(data: { 'data' => [] }))

        expect(perguntas.retirar!).to eq('saiu')
        expect(perguntas.porta.reload).to have_attributes(estado: 'retirada', perguntas: ['Tem vaga?'])
      end

      it 'e a releitura mostra que o login caiu: pede para entrar' do
        allow(cliente).to receive(:ler).and_return(lidas, resultado(sucesso: false, http: 401, code: 190))

        expect(perguntas.retirar!).to eq('entrar')
      end

      it 'e a releitura também falha: não afirma nada', :aggregate_failures do
        allow(cliente).to receive(:ler).and_return(lidas, resultado(sucesso: false, http: nil))

        expect(perguntas.retirar!).to eq('nao_sabemos')
        expect(perguntas.porta.reload.estado).to eq('publicada')
      end
    end

    it 'o login caiu: pede para entrar, sem reler nem tentar outra vez', :aggregate_failures do
      allow(cliente).to receive(:apagar).and_return(resultado(sucesso: false, http: 401, code: 190))

      expect(perguntas.retirar!).to eq('entrar')
      expect(cliente).to have_received(:ler).once
      expect(perguntas.porta.reload.estado).to eq('publicada')
    end
  end

  describe '#retirar! depois de uma recusa, com as de antes ainda no Instagram' do
    let(:recusadas) { { perguntas: ['Quanto custa?'], sugestao: ['Preço?'], tentativas: 1 } }

    before do
      allow(Rails).to receive(:cache).and_return(ActiveSupport::Cache::MemoryStore.new)
      allow(cliente).to receive(:apagar).and_return(resultado(data: { 'success' => true }))
    end

    it 'saem as de lá, que ficam guardadas, e a recusa continua na tela', :aggregate_failures do
      porta = porta_em('recusada', antes: [], **recusadas)
      no_instagram(nossas)
      described_class.new(inbox).conferir!

      expect(perguntas.no_instagram).to eq(['Tem vaga?'])
      expect(perguntas.retirar!(vistas: ['Tem vaga?'])).to eq('saiu')
      expect(perguntas.no_instagram).to eq([])
      expect(porta.reload).to have_attributes(estado: 'recusada', antes: nossas, **recusadas)
    end

    it 'trocaram enquanto a pessoa confirmava: não apaga, e a leitura nova fica para a tela', :aggregate_failures do
      porta_em('recusada', antes: [], **recusadas)
      no_instagram(do_dono)

      expect(perguntas.retirar!(vistas: ['Tem vaga?'])).to eq('mudaram')
      expect(cliente).not_to have_received(:apagar)
      expect(described_class.new(inbox).no_instagram).to eq(['Onde fica a loja?'])
    end

    it 'as nossas não tomam o lugar da cópia do que era do dono' do
      porta = porta_em('recusada', antes: do_dono, **recusadas)
      no_instagram(nossas)
      described_class.new(inbox).conferir!

      expect { perguntas.retirar!(vistas: ['Tem vaga?']) }.not_to(change { porta.reload.antes })
    end

    it 'sem confirmação, não diz que saíram', :aggregate_failures do
      porta = porta_em('recusada', antes: [], **recusadas)
      allow(cliente).to receive(:apagar).and_return(resultado(sucesso: false, http: nil))
      no_instagram(nossas)

      expect(perguntas.retirar!(vistas: ['Tem vaga?'])).to eq('continuam')
      expect(porta.reload).to have_attributes(estado: 'recusada', antes: [])
    end
  end

  describe '#retirar! com uma publicação por perto' do
    let(:trava) { Redis::LockManager.new }

    it 'espera a publicação em andamento, em vez de apagar antes dela', :aggregate_failures do
      porta = porta_em('publicada', perguntas: ['Tem vaga?'])
      allow(cliente).to receive(:apagar)
      trava.lock(described_class.trava(porta.id), 5.seconds)

      expect(perguntas.retirar!).to eq('nao_sabemos')
      expect(cliente).not_to have_received(:apagar)
      expect(porta.reload.estado).to eq('publicada')
    ensure
      trava.unlock(described_class.trava(porta.id))
    end

    it 'o dono mandou publicar enquanto o Instagram apagava: vale a publicação, e a trava é solta', :aggregate_failures do
      porta = porta_em('publicada', perguntas: ['Tem vaga?'])
      no_instagram(nossas)
      allow(cliente).to receive(:apagar) do
        described_class.new(inbox).publicar!(['Quanto custa?'])
        resultado(data: { 'success' => true })
      end

      expect(perguntas.retirar!).to eq('saiu')
      expect(porta.reload).to have_attributes(estado: 'publicando', perguntas: ['Quanto custa?'])
      expect(trava).not_to be_locked(described_class.trava(porta.id))
    end
  end

  describe '#sugerir!' do
    let(:escritor) { instance_double(Instagram::Portas::EscreverPerguntas, call: ['Vocês entregam?']) }

    it 'a IA escreve uma vez, e a sugestão fica guardada', :aggregate_failures do
      2.times { described_class.new(inbox).sugerir!(escritor) }

      expect(escritor).to have_received(:call).once
      expect(perguntas.porta.sugestao).to eq(['Vocês entregam?'])
    end

    it 'a IA não respondeu: a próxima abertura não espera por ela de novo' do
      allow(Rails).to receive(:cache).and_return(ActiveSupport::Cache::MemoryStore.new)
      allow(escritor).to receive(:call).and_return([])

      2.times { described_class.new(inbox).sugerir!(escritor) }

      expect(escritor).to have_received(:call).once
    end
  end
end
