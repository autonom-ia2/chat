require 'rails_helper'

# #4010: o que o turno sabe além do produto, para a fala poder dizer.
RSpec.describe Crm::MetaAds::ComentariosIa::Venda::Fontes do
  let(:account) { create(:account, locale: 'pt_BR') }
  let(:care) { create(:crm_meta_ads_comment_care, account: account, sells_text: 'Corte de cabelo', selling_since: 1.day.ago) }
  let(:as_quatro) { ['Tenho às 16.', 'Tenho 16h.', 'Tenho às 4 da tarde.', 'Tenho 4h da tarde.'] }
  let(:outra_hora) { ['Tenho às 3 da tarde.', 'Tenho às 17.', 'Tenho 5h da tarde.'] }

  def sai?(fala, lidos)
    Crm::MetaAds::ComentariosIa::Venda::Trechos.new(care).publicar([{ produto: care.id, texto: fala }], lidos: lidos).texto.present?
  end

  it 'a agenda devolveu 15:00: "tenho 15h" sai, "tenho 16h" não', :aggregate_failures do
    lidos = described_class.da_ferramenta({ horarios: ['2026-12-24T15:00:00-03:00'] }.to_json)

    expect(sai?('Tenho 15h.', lidos)).to be(true)
    expect(sai?('Dia 24/12 às 15h00.', lidos)).to be(true)
    expect(sai?('Tenho 16h.', lidos)).to be(false)
  end

  it 'o dia de uma data não vale como hora', :aggregate_failures do
    da_agenda = described_class.da_ferramenta({ livre: '2026-12-16T15:00' }.to_json)
    expect(['Tenho dia 16.', 'Tenho 15h.', 'Dia 16/12 às 15:00.'].map { |fala| sai?(fala, da_agenda) }).to all(be(true))
    erradas = ['Tenho 16h.', 'Tenho 16:00.', 'Tenho às 16 horas.', 'Tenho 16h30.', 'Tenho 16hr.', 'Tenho 16h😊 amanhã.', 'Às 16 h😊']
    expect(erradas.map { |fala| sai?(fala, da_agenda) }).to all(be(false))

    [described_class.do_texto('Turma em 16/12/2026'), described_class.do_texto('Turma em 16-12-2026'),
     described_class.datas({ quando: '16/12/2026 14:30' }.to_json)].each do |lidos|
      expect(sai?('No dia 16.', lidos)).to be(true)
      expect(sai?('Tenho 16h.', lidos)).to be(false)
    end
  end

  # A agenda devolveu 16:00. Os dois jeitos nativos: a data com hora, com ou sem fuso, e "HH:MM".
  [{ livre: '2027-01-05T16:00' }, { inicio: '2027-01-05T16:00:00-03:00' }, { quando: 'terça, 05/01, 16:00' }].each do |saida|
    it "a hora que a agenda devolveu sai de todo jeito que se fala (#{saida.keys.first})", :aggregate_failures do
      lidos = described_class.da_ferramenta(saida.to_json, fuso: 'America/Sao_Paulo')

      expect(as_quatro.map { |fala| sai?(fala, lidos) }).to all(be(true))
      expect(outra_hora.map { |fala| sai?(fala, lidos) }).to all(be(false))
      expect(sai?('Tenho das 5 às 16.', lidos + described_class.do_calendario(account))).to be(false)
    end
  end

  it 'a hora quebrada e o intervalo também valem no relógio de 12; prazo e "24 horas", não', :aggregate_failures do
    expect(sai?('Às 4:30 da tarde.', described_class.do_texto('Turma às 16h30'))).to be(true)
    expect(sai?('Das 9 às 6 da tarde.', described_class.do_texto('Aberto 9h-18h'))).to be(true)
    expect(sai?('Em 12 horas.', described_class.do_texto('Atendemos 24 horas'))).to be(false)
    expect(sai?('Das 2 às 5 da tarde.', described_class.do_texto('Aberto das 14h às 17h'))).to be(true)
    expect(sai?('São 4 aulas.', described_class.do_texto('Início às 16h'))).to be(false)
  end

  it '"às 16" e "das 16" são hora: o dia 16 do calendário não autoriza', :aggregate_failures do
    travel_to(Time.zone.local(2027, 1, 5, 12)) do
      calendario = described_class.do_calendario(account)
      expect(['Amanhã, dia 6.', 'No dia 16.', 'Em 16/01.'].map { |fala| sai?(fala, calendario) }).to all(be(true))
      expect(['Tenho às 16.', 'Tenho das 16 às 18.', 'Tenho às 4 da tarde.'].map { |fala| sai?(fala, calendario) }).to all(be(false))
    end
  end

  it 'o período depois do número faz dele uma hora: o dia do calendário não autoriza', :aggregate_failures do
    travel_to(Time.zone.local(2027, 1, 5, 12)) do
      calendario = described_class.do_calendario(account)
      horas = ['Tenho 10 da manhã.', 'Amanhã, 4 da tarde?', 'Tenho 8 da noite😊', 'Tenho 6 da madrugada.']
      expect(horas.map { |fala| sai?(fala, calendario) }).to all(be(false))
      expect(['Amanhã, dia 6.', 'No dia 10 de manhã.', 'São 10 da equipe.'].map { |fala| sai?(fala, calendario) }).to all(be(true))

      expect(sai?('Amanhã, 4 da tarde?', calendario + described_class.da_ferramenta({ livre: '2027-01-06T16:00' }.to_json))).to be(true)
      expect(sai?('Tenho 10 da manhã.', calendario + described_class.da_ferramenta({ livre: '2027-01-06T10:00' }.to_json))).to be(true)
      expect(sai?('Até 6 da tarde.', calendario + described_class.do_texto('Aberto das 8 às 6'))).to be(true)
    end
  end

  it 'nas duas opções, uma sendo hora, a outra também é', :aggregate_failures do
    travel_to(Time.zone.local(2027, 1, 5, 12)) do
      agenda = ->(*horas) { described_class.do_calendario(account) + described_class.da_ferramenta({ livres: horas }.to_json) }
      onze = agenda.call('2027-01-06T11:00')
      inventadas = ['Tenho 10 ou 11 da manhã.', 'Tenho 10 e 11h.', 'Tenho às 11 ou 12.', 'Tenho 11h ou 12, qual prefere?', 'Às 11 ou 12 de manhã.']
      expect(inventadas.map { |fala| sai?(fala, onze) }).to all(be(false))
      certas = ['Dia 6 ou 7, às 11h.', 'É dia 6 e 11h está livre.', 'Dia 6 às 11h ou 7 às 11h.', '6 de janeiro às 11h ou 7 de janeiro às 11h.']
      expect(certas.map { |fala| sai?(fala, onze) }).to all(be(true))

      tarde = agenda.call('2027-01-06T15:00', '2027-01-06T16:00')
      expect(['Tenho 3 ou 4 da tarde.', 'Tenho às 3 ou 4.'].map { |fala| sai?(fala, tarde) }).to all(be(true))
    end
  end

  it 'o número só é dia com o mês: "às 9 ou 10 de hoje" são duas horas', :aggregate_failures do
    travel_to(Time.zone.local(2027, 1, 5, 12)) do
      agenda = ->(hora) { described_class.do_calendario(account) + described_class.da_ferramenta({ livre: hora }.to_json) }
      nove = agenda.call('2027-01-05T09:00')
      inventadas = ['Tenho às 9 ou 10 de hoje.', 'Tenho às 9 ou 10 de amanhã.', 'Tenho às 9 e 10 de hoje😊', 'Às 9h ou 10 de manhã.']
      expect(inventadas.map { |fala| sai?(fala, nove) }).to all(be(false))
      expect(['Tenho às 9 de hoje.', 'Tenho às 9 de hoje ou dia 10 de janeiro.'].map { |fala| sai?(fala, nove) }).to all(be(true))

      onze = agenda.call('2027-01-06T11:00')
      certas = ['Tenho às 11h ou 7 de janeiro.', 'Às 11h ou 7 de jan.', 'No dia 10 de janeiro.', 'Dia 6 às 11h ou 7 às 11h.']
      expect(certas.map { |fala| sai?(fala, onze) }).to all(be(true))
    end
  end

  it 'o texto que termina em "ou" ou "e" é lido', :aggregate_failures do
    ['Umas 10 ou', 'às 10 e', 'ou 10h', 'e'].each { |fala| expect { described_class.do_texto(fala) }.not_to raise_error }
  end

  it 'o número escrito vale também depois de "das"' do
    expect(sai?('Uma das 16 aulas é ao vivo.', described_class.do_texto('São 16 aulas'))).to be(true)
  end

  it 'o número dentro de um endereço não vale sozinho' do
    expect(sai?('Tenho 16h.', described_class.do_texto('Curso: https://loja.example/curso-16-2026'))).to be(false)
  end

  it 'o número escrito e o que a ferramenta devolveu seguem valendo como hora', :aggregate_failures do
    expect(sai?('Das 9h às 18h.', described_class.do_texto('Atendemos das 9 às 18'))).to be(true)
    expect(sai?('Das 9 às 18.', described_class.do_texto('Atendemos 9h-18h'))).to be(true)
    expect(sai?('Tenho 15h.', described_class.da_ferramenta({ hora: 15 }.to_json))).to be(true)
  end

  it 'o catálogo devolveu 189.9: vale como dinheiro, só inteiro', :aggregate_failures do
    lidos = described_class.da_ferramenta({ preco: 189.9 }.to_json)

    expect(sai?('Sai por R$ 189,90.', lidos)).to be(true)
    expect(sai?('Sai por R$ 189.', lidos)).to be(false)
  end

  it 'a hora em UTC vale no fuso da conta, com o dia certo', :aggregate_failures do
    lidos = described_class.da_ferramenta({ livre: '2026-12-25T01:00:00Z' }.to_json, fuso: 'America/Sao_Paulo')

    expect(sai?('Tenho dia 24/12 às 22h.', lidos)).to be(true)
    expect(sai?('Tenho às 21h.', lidos)).to be(false)
  end

  it 'a hora sem fuso vale como está, sem converter', :aggregate_failures do
    lidos = described_class.da_ferramenta({ livre: '2026-12-25T10:00:00' }.to_json, fuso: 'Asia/Tokyo')

    expect(sai?('Tenho às 10h.', lidos)).to be(true)
    expect(sai?('Tenho às 19h.', lidos)).to be(false)
    expect(described_class.no_fuso('2026-12-25T10:00:00', 'Asia/Tokyo')).to eq([])
  end

  it 'do histórico, só as datas', :aggregate_failures do
    lidos = described_class.datas({ quando: '10/12/2026 14:30', texto: 'O curso sai por R$ 50' }.to_json)

    expect(sai?('No dia 10/12 combinamos.', lidos)).to be(true)
    expect(sai?('Continua R$ 50.', lidos)).to be(false)
  end

  it 'saída que não é JSON vale pelo que está escrito', :aggregate_failures do
    lidos = described_class.da_ferramenta('Temos 3 vagas, das 9h-18h')

    expect(sai?('Restam 3 vagas, das 9h às 18h.', lidos)).to be(true)
    expect(sai?('Sai por R$ 3.', lidos)).to be(false)
  end

  it 'hoje e os próximos dias valem', :aggregate_failures do
    travel_to(Time.zone.local(2026, 12, 23, 15)) do
      lidos = described_class.do_calendario(account)

      expect(sai?('Amanhã, dia 24/12.', lidos)).to be(true)
      expect(sai?('Dia 24/11.', lidos)).to be(false)
    end
  end
end
