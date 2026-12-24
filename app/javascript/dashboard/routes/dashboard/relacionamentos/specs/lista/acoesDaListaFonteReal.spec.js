import CompanyAPI from 'dashboard/api/companies';
import ContactAPI from 'dashboard/api/contacts';
import LabelsAPI from 'dashboard/api/labels';
import RelacionamentosAPI from 'dashboard/api/relacionamentos';
import { acoesDaListaFonte } from '../../fonte/acoesDaListaFonte';
import { PESSOAS_POR_FATIA } from '../../fonte/emFatias';

// A fonte real das ações em grupo (#2894): fala com o servidor pelo cliente de
// API, manda as pessoas em fatias, uma depois da outra, e devolve o que a tela
// lê. O contrato do servidor está em
// spec/requests/api/v1/accounts/relacionamentos_acoes_spec.rb.
vi.mock('dashboard/api/relacionamentos', () => ({
  default: {
    funis: vi.fn(),
    criarCards: vi.fn(),
    criarPublico: vi.fn(),
    aplicarEtiqueta: vi.fn(),
    tirarEtiqueta: vi.fn(),
    exportarPessoas: vi.fn(),
    apagar: vi.fn(),
  },
}));
vi.mock('dashboard/api/labels', () => ({ default: { get: vi.fn() } }));
vi.mock('dashboard/api/contacts', () => ({
  default: {
    create: vi.fn(),
    update: vi.fn(),
    destroyAvatar: vi.fn(),
    destroyCustomAttributes: vi.fn(),
  },
}));
vi.mock('dashboard/api/companies', () => ({
  default: { create: vi.fn(), search: vi.fn() },
}));

const real = () => acoesDaListaFonte({ demo: null });
const pessoas = quantas =>
  Array.from({ length: quantas }, (_, i) => ({
    id: i + 1,
    name: `Pessoa ${i + 1}`,
  }));
const ids = (de, ate) => Array.from({ length: ate - de + 1 }, (_, i) => de + i);
const erroHttp = status =>
  Object.assign(new Error(`Request failed with status code ${status}`), {
    response: { status, data: { error: 'pedido recusado' } },
  });
// O servidor responde quantas deram certo na fatia que recebeu.
const respondeAFatia = (metodo, contagem, deFora = () => []) =>
  RelacionamentosAPI[metodo].mockImplementation(async corpo => {
    const fora = deFora(corpo.pessoa_ids);
    return {
      data: {
        [contagem]: corpo.pessoa_ids.length - fora.length,
        de_fora: fora,
      },
    };
  });
const adiada = () => {
  let resolver;
  const promessa = new Promise(resolve => {
    resolver = resolve;
  });
  return { promessa, resolver };
};

afterEach(() => {
  vi.resetAllMocks();
});

describe('leituras', () => {
  it('não é a demonstração', () => {
    expect(real().usaDemo).toBe(false);
  });

  it('funis devolve os funis com as etapas como o servidor mandou', async () => {
    const funis = [
      { id: 3, nome: 'Vendas', etapas: [{ id: 4, nome: 'Novo' }] },
    ];
    RelacionamentosAPI.funis.mockResolvedValue({ data: funis });
    expect(await real().funis()).toEqual(funis);
  });

  it('funis repassa o 401 de quem não pode ver o CRM', async () => {
    const recusado = erroHttp(401);
    RelacionamentosAPI.funis.mockRejectedValue(recusado);
    await expect(real().funis()).rejects.toBe(recusado);
  });

  it('etiquetas lê as da conta pelo cliente que o painel já usa, com a cor, em ordem alfabética', async () => {
    LabelsAPI.get.mockResolvedValue({
      data: {
        payload: [
          { title: 'site', color: '#0F766E' },
          { title: 'feira', color: '#1F6FEB' },
        ],
      },
    });
    expect(await real().etiquetas()).toEqual([
      { nome: 'feira', cor: '#1F6FEB' },
      { nome: 'site', cor: '#0F766E' },
    ]);
    expect(LabelsAPI.get).toHaveBeenCalledWith(true);
  });
});

describe('fatias', () => {
  it('a fatia tem 50 pessoas', () => {
    expect(PESSOAS_POR_FATIA).toBe(50);
  });

  it('manda os ids de 50 em 50, uma fatia depois da outra', async () => {
    const esperas = [adiada(), adiada(), adiada()];
    RelacionamentosAPI.apagar
      .mockReturnValueOnce(esperas[0].promessa)
      .mockReturnValueOnce(esperas[1].promessa)
      .mockReturnValueOnce(esperas[2].promessa);
    const pronto = real().apagar({ pessoas: pessoas(120) });
    await Promise.resolve();
    expect(RelacionamentosAPI.apagar).toHaveBeenCalledTimes(1);
    esperas[0].resolver({ data: { apagadas: 50, de_fora: [] } });
    await vi.waitFor(() =>
      expect(RelacionamentosAPI.apagar).toHaveBeenCalledTimes(2)
    );
    esperas[1].resolver({ data: { apagadas: 50, de_fora: [] } });
    await vi.waitFor(() =>
      expect(RelacionamentosAPI.apagar).toHaveBeenCalledTimes(3)
    );
    esperas[2].resolver({ data: { apagadas: 20, de_fora: [] } });
    await pronto;
    expect(
      RelacionamentosAPI.apagar.mock.calls.map(([corpo]) => corpo)
    ).toEqual([
      { pessoa_ids: ids(1, 50) },
      { pessoa_ids: ids(51, 100) },
      { pessoa_ids: ids(101, 120) },
    ]);
  });

  it('soma o que cada fatia fez e junta quem ficou de fora, traduzindo `de_fora`', async () => {
    const fora = lote =>
      lote
        .filter(id => id === 7 || id === 60)
        .map(id => ({ id, nome: `Pessoa ${id}`, motivo: 'nao_apagada' }));
    respondeAFatia('apagar', 'apagadas', fora);
    expect(await real().apagar({ pessoas: pessoas(120) })).toEqual({
      apagadas: 118,
      deFora: [
        { id: 7, nome: 'Pessoa 7', motivo: 'nao_apagada' },
        { id: 60, nome: 'Pessoa 60', motivo: 'nao_apagada' },
      ],
      faltam: [],
      erro: null,
    });
  });

  it('avisa o andamento a cada fatia: feitas de total', async () => {
    respondeAFatia('apagar', 'apagadas');
    const aoAndar = vi.fn();
    await real().apagar({ pessoas: pessoas(120), aoAndar });
    expect(aoAndar.mock.calls.map(([passo]) => passo)).toEqual([
      { feitas: 50, total: 120 },
      { feitas: 100, total: 120 },
      { feitas: 120, total: 120 },
    ]);
  });

  it.each([
    ['rede', new Error('Network Error')],
    ['500', erroHttp(500)],
    ['422', erroHttp(422)],
  ])(
    'falha de %s na 2ª fatia: para ali e devolve o parcial com o erro',
    async (_qual, falha) => {
      respondeAFatia('apagar', 'apagadas');
      RelacionamentosAPI.apagar.mockImplementationOnce(async () => ({
        data: {
          apagadas: 49,
          de_fora: [{ id: 3, nome: null, motivo: 'nao_existe_mais' }],
        },
      }));
      RelacionamentosAPI.apagar.mockRejectedValueOnce(falha);
      const todas = pessoas(120);
      const resultado = await real().apagar({ pessoas: todas });
      expect(RelacionamentosAPI.apagar).toHaveBeenCalledTimes(2);
      expect(resultado).toEqual({
        apagadas: 49,
        deFora: [{ id: 3, nome: null, motivo: 'nao_existe_mais' }],
        faltam: todas.slice(50),
        erro: falha,
      });
    }
  );

  it('falha já na 1ª fatia: nada feito, todas faltam e o erro vem junto', async () => {
    const falha = erroHttp(500);
    RelacionamentosAPI.apagar.mockRejectedValue(falha);
    const todas = pessoas(3);
    expect(await real().apagar({ pessoas: todas })).toEqual({
      apagadas: 0,
      deFora: [],
      faltam: todas,
      erro: falha,
    });
  });

  it('tentar de novo só com as que faltam manda só elas', async () => {
    respondeAFatia('apagar', 'apagadas');
    RelacionamentosAPI.apagar.mockImplementationOnce(async () => ({
      data: { apagadas: 50, de_fora: [] },
    }));
    RelacionamentosAPI.apagar.mockRejectedValueOnce(erroHttp(500));
    const primeira = await real().apagar({ pessoas: pessoas(120) });
    RelacionamentosAPI.apagar.mockClear();
    const segunda = await real().apagar({ pessoas: primeira.faltam });
    expect(
      RelacionamentosAPI.apagar.mock.calls.map(([corpo]) => corpo)
    ).toEqual([{ pessoa_ids: ids(51, 100) }, { pessoa_ids: ids(101, 120) }]);
    expect(segunda).toEqual({
      apagadas: 70,
      deFora: [],
      faltam: [],
      erro: null,
    });
  });

  it('para antes da próxima fatia quando pedem para parar, sem erro', async () => {
    respondeAFatia('apagar', 'apagadas');
    const todas = pessoas(120);
    const deveParar = () => RelacionamentosAPI.apagar.mock.calls.length >= 1;
    expect(await real().apagar({ pessoas: todas, deveParar })).toEqual({
      apagadas: 50,
      deFora: [],
      faltam: todas.slice(50),
      erro: null,
    });
  });
});

describe('cada escrita manda o corpo que o servidor espera', () => {
  it('criarCards: pessoa_ids, funil_id e etapa_id, e devolve `criados`', async () => {
    respondeAFatia('criarCards', 'criados', lote =>
      lote
        .filter(id => id === 2)
        .map(id => ({ id, nome: 'Bia', motivo: 'ja_tem_card' }))
    );
    expect(
      await real().criarCards({ pessoas: pessoas(3), funilId: 3, etapaId: 4 })
    ).toEqual({
      criados: 2,
      deFora: [{ id: 2, nome: 'Bia', motivo: 'ja_tem_card' }],
      faltam: [],
      erro: null,
    });
    expect(RelacionamentosAPI.criarCards).toHaveBeenCalledWith({
      pessoa_ids: [1, 2, 3],
      funil_id: 3,
      etapa_id: 4,
    });
  });

  // #4144 — um Público só: vai todo mundo num pedido, mesmo acima da fatia.
  it('criarPublico: todas as pessoas de uma vez, com o nome do grupo', async () => {
    RelacionamentosAPI.criarPublico.mockResolvedValue({
      data: { publico_id: 9, entraram: 1190, de_fora: 10 },
    });
    expect(
      await real().criarPublico({
        pessoas: pessoas(1200),
        nome: 'Tem auto, não tem residencial',
      })
    ).toEqual({ publicoId: 9, deFora: 10 });
    expect(RelacionamentosAPI.criarPublico).toHaveBeenCalledTimes(1);
    expect(RelacionamentosAPI.criarPublico).toHaveBeenCalledWith({
      pessoa_ids: pessoas(1200).map(({ id }) => id),
      nome: 'Tem auto, não tem residencial',
    });
  });

  it('aplicarEtiqueta: pessoa_ids e etiquetas, e devolve `aplicadas`', async () => {
    respondeAFatia('aplicarEtiqueta', 'aplicadas');
    expect(
      await real().aplicarEtiqueta({
        pessoas: pessoas(2),
        etiquetas: ['feira', 'site'],
      })
    ).toEqual({ aplicadas: 2, deFora: [], faltam: [], erro: null });
    expect(RelacionamentosAPI.aplicarEtiqueta).toHaveBeenCalledWith({
      pessoa_ids: [1, 2],
      etiquetas: ['feira', 'site'],
    });
  });

  // #3062 — tirar etiquetas: o mesmo corpo de pôr, noutro endereço.
  it('tirarEtiqueta: pessoa_ids e etiquetas, e devolve `tiradas`', async () => {
    respondeAFatia('tirarEtiqueta', 'tiradas');
    expect(
      await real().tirarEtiqueta({ pessoas: pessoas(2), etiquetas: ['feira'] })
    ).toEqual({ tiradas: 2, deFora: [], faltam: [], erro: null });
    expect(RelacionamentosAPI.tirarEtiqueta).toHaveBeenCalledWith({
      pessoa_ids: [1, 2],
      etiquetas: ['feira'],
    });
  });

  it('apagar: só pessoa_ids, e devolve `apagadas`', async () => {
    respondeAFatia('apagar', 'apagadas');
    expect(await real().apagar({ pessoas: pessoas(2) })).toEqual({
      apagadas: 2,
      deFora: [],
      faltam: [],
      erro: null,
    });
    expect(RelacionamentosAPI.apagar).toHaveBeenCalledWith({
      pessoa_ids: [1, 2],
    });
  });
});

// #3062 — "Baixar planilha", "Nova pessoa" e "Editar" da linha.
describe('planilha e pessoa', () => {
  it('exportar manda a consulta da tela sem a página e devolve o e-mail', async () => {
    RelacionamentosAPI.exportarPessoas.mockResolvedValue({
      data: { email: 'ana@exemplo.com.br' },
    });
    expect(
      await real().exportar({
        aba: 'pessoas',
        grupo: 'clientes',
        busca: 'ana',
        ordem: 'cidade_a_z',
        pagina: 3,
        filtros: { cidade: 'Campinas', empresa: '', etiqueta: '' },
      })
    ).toEqual({ email: 'ana@exemplo.com.br' });
    expect(RelacionamentosAPI.exportarPessoas).toHaveBeenCalledWith({
      grupo: 'clientes',
      busca: 'ana',
      ordem: 'cidade_a_z',
      'filtros[cidade]': 'Campinas',
    });
  });

  it('exportar repassa a recusa do servidor', async () => {
    const recusado = erroHttp(401);
    RelacionamentosAPI.exportarPessoas.mockRejectedValue(recusado);
    await expect(real().exportar({ grupo: 'todos' })).rejects.toBe(recusado);
  });

  // #3075 — o pedido da gaveta (ficha/informacoes.js#pedidoParaSalvar).
  const pedido = (contato, extra) => ({
    contato,
    empresaNova: null,
    foto: null,
    apagar: [],
    ...extra,
  });

  it('criarPessoa manda os dados ao contato e devolve o contato criado', async () => {
    const criado = { id: 9, name: 'Ana Albuquerino' };
    ContactAPI.create.mockResolvedValue({
      data: { payload: { contact: criado } },
    });
    const contato = { name: 'Ana Albuquerino', email: null };
    expect(await real().criarPessoa(pedido(contato))).toEqual(criado);
    expect(ContactAPI.create).toHaveBeenCalledWith(contato);
    expect(ContactAPI.update).not.toHaveBeenCalled();
  });

  it('criarPessoa com empresa nova e foto: cadastra, cria e põe a foto na criada', async () => {
    CompanyAPI.search.mockResolvedValue({ data: { payload: [] } });
    CompanyAPI.create.mockResolvedValue({
      data: { payload: { id: 4, name: 'Oficina do Bruno' } },
    });
    ContactAPI.create.mockResolvedValue({
      data: { payload: { contact: { id: 9, name: 'Bruno' } } },
    });
    ContactAPI.update.mockResolvedValue({ data: { payload: { id: 9 } } });
    const arquivo = new File(['x'], 'foto.png', { type: 'image/png' });
    await real().criarPessoa(
      pedido(
        { name: 'Bruno', additional_attributes: {} },
        { empresaNova: 'Oficina do Bruno', foto: { arquivo, previa: 'blob:x' } }
      )
    );
    expect(ContactAPI.create).toHaveBeenCalledWith({
      name: 'Bruno',
      company_id: 4,
      additional_attributes: { company_name: 'Oficina do Bruno' },
    });
    const [id, corpo] = ContactAPI.update.mock.calls[0];
    expect(id).toBe(9);
    expect(corpo.get('avatar')).toBeInstanceOf(File);
  });

  it('foto que falha depois da pessoa criada: a nova tentativa não cria outra pessoa', async () => {
    ContactAPI.create.mockResolvedValue({
      data: { payload: { contact: { id: 9, name: 'Bruno' } } },
    });
    ContactAPI.update.mockRejectedValueOnce(
      Object.assign(new Error('500'), { response: { status: 500 } })
    );
    const arquivo = new File(['x'], 'foto.png', { type: 'image/png' });
    const comFoto = pedido(
      { name: 'Bruno', additional_attributes: {} },
      { foto: { arquivo, previa: 'blob:x' } }
    );
    const falha = await real()
      .criarPessoa(comFoto)
      .catch(erro => erro);
    expect(falha.name).toBe('GravouEmParte');
    expect(falha.retomada.pessoa).toEqual({ id: 9, name: 'Bruno' });

    ContactAPI.update.mockResolvedValue({ data: { payload: { id: 9 } } });
    expect(await real().criarPessoa(comFoto, falha.retomada)).toEqual({
      id: 9,
      name: 'Bruno',
    });
    expect(ContactAPI.create).toHaveBeenCalledTimes(1);
    const [id, corpo] = ContactAPI.update.mock.calls.at(-1);
    expect(id).toBe(9);
    expect(corpo).toBeInstanceOf(FormData);
  });

  it('salvarPessoa grava no contato pelo id', async () => {
    ContactAPI.update.mockResolvedValue({ data: { payload: { id: 9 } } });
    const contato = { name: 'Ana Albuquerino' };
    await real().salvarPessoa(9, pedido(contato));
    expect(ContactAPI.update).toHaveBeenCalledWith(9, contato);
  });

  it('o 422 do e-mail repetido sobe como veio', async () => {
    const repetido = Object.assign(new Error('422'), {
      response: { status: 422, data: { attributes: ['email'] } },
    });
    ContactAPI.create.mockRejectedValue(repetido);
    await expect(real().criarPessoa(pedido({ name: 'Ana' }))).rejects.toBe(
      repetido
    );
  });
});
