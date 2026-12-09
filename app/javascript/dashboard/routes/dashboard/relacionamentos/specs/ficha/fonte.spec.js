import { fichaFonte } from '../../fonte/fichaFonte';
import { demoDaFicha, esquecerEscritas } from '../../demo/ficha';
import { pessoas } from '../../demo/base';
import { semAcento } from '../../fonte/texto';

// A fonte da ficha e os dados fictícios dela (#2894).
const ID_CLIENTE_COMPLETO = 23;
const ID_RECUSOU_MANUAL = 203;
const ID_NUNCA_CONVERSOU = 39;
const ID_EMPRESA_COM_GENTE = 2;
const ID_QUE_NAO_EXISTE = 9999;

const fonte = fichaFonte({ demo: 'cheio', atraso: 0 });

// Os horários da demonstração são "tantos dias atrás" a partir de agora, e
// cada leitura recalcula: com o relógio parado (só a data; o setTimeout do
// atraso continua de verdade), duas leituras seguidas não cruzam a virada de
// um segundo (#3520).
beforeEach(() => {
  esquecerEscritas();
  vi.useFakeTimers({ toFake: ['Date'] });
  vi.setSystemTime(new Date('2026-11-11T12:00:00Z'));
});
afterEach(() => {
  vi.useRealTimers();
});

describe('fichaFonte sem demonstração', () => {
  // O que a fonte real faz está em fonteReal.spec.js.
  it('é a fonte real', () => {
    expect(fichaFonte({ demo: null }).usaDemo).toBe(false);
  });

  it('ignora a demonstração quando o módulo não existe (produção)', async () => {
    const real = fichaFonte({ demo: 'cheio', carregarDemo: null });
    expect(real.usaDemo).toBe(false);
  });
});

describe('fichaFonte com ?demo=vazio', () => {
  const vazia = fichaFonte({ demo: 'vazio', atraso: 0 });

  it('não acha ninguém e lista nada', async () => {
    expect(await vazia.pessoa(1)).toBeNull();
    expect(await vazia.empresa(1)).toBeNull();
    expect(await vazia.conversas(1)).toEqual([]);
    expect(await vazia.pessoasDaEmpresa(1)).toEqual([]);
  });

  it('recusa escrita com "não achei"', async () => {
    await expect(vazia.salvar(1, {})).rejects.toMatchObject({
      name: 'NAO_ACHEI',
    });
  });
});

describe('dados da demonstração', () => {
  it('são sempre os mesmos para o mesmo id', async () => {
    expect(await fonte.conversas(ID_CLIENTE_COMPLETO)).toEqual(
      await fonte.conversas(ID_CLIENTE_COMPLETO)
    );
    expect(await fonte.cards(ID_CLIENTE_COMPLETO)).toEqual(
      await fonte.cards(ID_CLIENTE_COMPLETO)
    );
  });

  it('dão a quem é cliente conversas, cards, notas e arquivos', async () => {
    const [pessoa, conversas, cards, notas, arquivos, origem] =
      await Promise.all([
        fonte.pessoa(ID_CLIENTE_COMPLETO),
        fonte.conversas(ID_CLIENTE_COMPLETO),
        fonte.cards(ID_CLIENTE_COMPLETO),
        fonte.notas(ID_CLIENTE_COMPLETO),
        fonte.arquivos(ID_CLIENTE_COMPLETO),
        fonte.origem(ID_CLIENTE_COMPLETO),
      ]);
    expect(pessoa.contact_type).toBe('customer');
    expect(conversas.length).toBeGreaterThan(3);
    expect(cards.length).toBeGreaterThan(0);
    expect(notas.length).toBeGreaterThan(0);
    expect(arquivos.length).toBeGreaterThan(0);
    expect(['lista', 'canal']).toContain(origem.tipo);
  });

  it('dão a todo cliente ao menos um card ganho', () => {
    const clientes = pessoas().filter(p => p.contact_type === 'customer');
    expect(clientes.length).toBeGreaterThan(0);
    clientes.forEach(cliente => {
      expect(
        demoDaFicha.cards(cliente.id).some(c => c.situacao === 'ganho')
      ).toBe(true);
    });
  });

  it('não dão conversa nem arquivo a quem nunca conversou', () => {
    const quietos = pessoas().filter(p => !p.last_activity_at);
    expect(quietos.length).toBeGreaterThan(0);
    quietos.forEach(quieto => {
      expect(demoDaFicha.conversas(quieto.id)).toEqual([]);
      expect(demoDaFicha.arquivos(quieto.id)).toEqual([]);
    });
  });

  it('ordenam as conversas da mais nova para a mais antiga', async () => {
    const conversas = await fonte.conversas(ID_CLIENTE_COMPLETO);
    const quandos = conversas.map(c => c.quando);
    expect(quandos).toEqual([...quandos].sort((a, b) => b - a));
  });

  it('trazem informações criadas pela conta e a pessoa que recusou com origem', async () => {
    const recusou = await fonte.pessoa(ID_RECUSOU_MANUAL);
    expect(recusou.opted_out_at).toBeTruthy();
    expect(recusou.opt_out_source).toBe('manual');
    const sem = await fonte.pessoa(ID_NUNCA_CONVERSOU);
    expect(sem.last_activity_at).toBeNull();
  });

  it('não têm nada de seguro nos textos', () => {
    const texto = JSON.stringify(
      demoDaFicha.conversas(ID_CLIENTE_COMPLETO)
    ).toLowerCase();
    expect(texto).not.toContain('seguro');
    expect(texto).not.toContain('apólice');
  });
});

describe('escritas da demonstração', () => {
  it('salvar guarda na memória e devolve cópia nova', async () => {
    const antes = await fonte.pessoa(ID_CLIENTE_COMPLETO);
    const pedido = {
      contato: {
        name: 'Nome Novo',
        email: 'novo@exemplo.com.br',
        phone_number: antes.phone_number,
        additional_attributes: {
          city: 'Bauru',
          company_name: antes.additional_attributes.company_name,
        },
        custom_attributes: { cpf: '52998224725' },
      },
      empresaNova: null,
      foto: null,
      apagar: [],
    };
    const copiaDoPedido = JSON.stringify(pedido);
    const salvo = await fonte.salvar(ID_CLIENTE_COMPLETO, pedido);
    expect(salvo.name).toBe('Nome Novo');
    expect(
      (await fonte.pessoa(ID_CLIENTE_COMPLETO)).additional_attributes.city
    ).toBe('Bauru');
    expect(JSON.stringify(pedido)).toBe(copiaDoPedido);
    expect(salvo).not.toBe(await fonte.pessoa(ID_CLIENTE_COMPLETO));
    expect(antes.name).not.toBe('Nome Novo');
  });

  it('salvar apaga os campos pedidos e mantém os outros', async () => {
    const antes = await fonte.pessoa(ID_CLIENTE_COMPLETO);
    const [chave] = Object.keys(antes.custom_attributes);
    const salvo = await fonte.salvar(ID_CLIENTE_COMPLETO, {
      contato: {
        name: antes.name,
        email: antes.email,
        phone_number: antes.phone_number,
        additional_attributes: {},
        custom_attributes: { cor_favorita: 'azul' },
      },
      empresaNova: null,
      foto: null,
      apagar: [chave],
    });
    expect(salvo.custom_attributes).not.toHaveProperty(chave);
    expect(salvo.custom_attributes.cor_favorita).toBe('azul');
  });

  it('buscarEmpresas acha as empresas inventadas pelo nome', async () => {
    const [primeira] = await fonte.buscarEmpresas('a');
    expect(primeira).toEqual({
      id: expect.any(Number),
      nome: expect.any(String),
    });
  });

  it('marcar como cliente vale na hora e dá um card ganho', async () => {
    expect((await fonte.pessoa(ID_NUNCA_CONVERSOU)).contact_type).toBe('lead');
    const cliente = await fonte.marcarCliente(ID_NUNCA_CONVERSOU);
    expect(cliente.contact_type).toBe('customer');
    expect(cliente.customer_since).toBeGreaterThan(0);
    const cards = await fonte.cards(ID_NUNCA_CONVERSOU);
    expect(cards.some(c => c.situacao === 'ganho')).toBe(true);
  });

  it('desmarcar cliente desfaz o marcar, e marcar de novo volta', async () => {
    await fonte.marcarCliente(ID_NUNCA_CONVERSOU);
    const desmarcada = await fonte.desmarcarCliente(ID_NUNCA_CONVERSOU);
    expect(desmarcada).toMatchObject({
      contact_type: 'lead',
      customer_since: null,
    });
    expect((await fonte.pessoa(ID_NUNCA_CONVERSOU)).contact_type).toBe('lead');
    const deNovo = await fonte.marcarCliente(ID_NUNCA_CONVERSOU);
    expect(deNovo.contact_type).toBe('customer');
  });

  it('desmarcar cliente vale também para quem já era cliente', async () => {
    const antes = await fonte.pessoa(ID_CLIENTE_COMPLETO);
    expect(antes.contact_type).toBe('customer');
    const desmarcada = await fonte.desmarcarCliente(ID_CLIENTE_COMPLETO);
    expect(desmarcada).toMatchObject({
      contact_type: 'lead',
      customer_since: null,
    });
    expect(await fonte.pessoa(ID_CLIENTE_COMPLETO)).toMatchObject({
      contact_type: 'lead',
      customer_since: null,
    });
  });

  it('guardar nota põe a nota no topo, com quem escreveu', async () => {
    const antes = await fonte.notas(ID_CLIENTE_COMPLETO);
    const nota = await fonte.guardarNota(
      ID_CLIENTE_COMPLETO,
      'Ligar na segunda.'
    );
    const depois = await fonte.notas(ID_CLIENTE_COMPLETO);
    expect(depois).toHaveLength(antes.length + 1);
    expect(depois[0]).toMatchObject({
      id: nota.id,
      texto: 'Ligar na segunda.',
      autor: 'Você',
    });
  });

  it('liberar mensagens tira o pedido de parar', async () => {
    const liberada = await fonte.liberarMensagens(ID_RECUSOU_MANUAL);
    expect(liberada.opted_out_at).toBeNull();
    expect(liberada.opt_out_source).toBeNull();
    expect((await fonte.pessoa(ID_RECUSOU_MANUAL)).opted_out_at).toBeNull();
  });

  it('escrita em quem não existe diz "não achei"', async () => {
    await expect(fonte.marcarCliente(ID_QUE_NAO_EXISTE)).rejects.toMatchObject({
      name: 'NAO_ACHEI',
    });
    await expect(
      fonte.desmarcarCliente(ID_QUE_NAO_EXISTE)
    ).rejects.toMatchObject({ name: 'NAO_ACHEI' });
    expect(await fonte.pessoa(ID_QUE_NAO_EXISTE)).toBeNull();
  });
});

describe('empresa', () => {
  it('traz a empresa, as pessoas dela, as conversas e os cards', async () => {
    const [empresa, gente, conversas, cards] = await Promise.all([
      fonte.empresa(ID_EMPRESA_COM_GENTE),
      fonte.pessoasDaEmpresa(ID_EMPRESA_COM_GENTE),
      fonte.conversasDaEmpresa(ID_EMPRESA_COM_GENTE),
      fonte.cardsDaEmpresa(ID_EMPRESA_COM_GENTE),
    ]);
    expect(empresa.contacts_count).toBe(gente.length);
    expect(gente.every(p => p.company_id === ID_EMPRESA_COM_GENTE)).toBe(true);
    expect(conversas.every(c => c.pessoa)).toBe(true);
    expect(cards.every(c => c.pessoa)).toBe(true);
    const quandos = conversas.map(c => c.quando);
    expect(quandos).toEqual([...quandos].sort((a, b) => b - a));
  });

  // #3078 — tirar e pôr pessoa mudam a lista de Pessoas e o número da empresa.
  it('tirar pessoa a tira de Pessoas e do número de pessoas', async () => {
    const [primeira, ...resto] =
      await fonte.pessoasDaEmpresa(ID_EMPRESA_COM_GENTE);
    await fonte.tirarPessoaDaEmpresa(ID_EMPRESA_COM_GENTE, primeira.id);
    const depois = await fonte.pessoasDaEmpresa(ID_EMPRESA_COM_GENTE);
    expect(depois.map(item => item.id)).toEqual(resto.map(item => item.id));
    expect((await fonte.empresa(ID_EMPRESA_COM_GENTE)).contacts_count).toBe(
      resto.length
    );
  });

  it('pôr pessoa a põe em Pessoas, mesmo vinda de outra empresa', async () => {
    const [achada] = await fonte.buscarPessoasParaEmpresa(
      ID_EMPRESA_COM_GENTE,
      'a'
    );
    await fonte.porPessoaNaEmpresa(ID_EMPRESA_COM_GENTE, achada.id);
    const depois = await fonte.pessoasDaEmpresa(ID_EMPRESA_COM_GENTE);
    expect(depois.map(item => item.id)).toContain(achada.id);
  });

  it('não acha empresa que não existe', async () => {
    expect(await fonte.empresa(ID_QUE_NAO_EXISTE)).toBeNull();
  });
});

// Uma amostra basta para provar a variedade: passar as 240 pessoas pela fonte
// deixa o teste lento e ele estoura o tempo com a máquina carregada.
const AMOSTRA = 60;
const amostra = () => pessoas().slice(0, AMOSTRA);

describe('redes sociais fictícias', () => {
  it('sem acento, e o LinkedIn tem formato diferente do Instagram', async () => {
    const todas = await Promise.all(amostra().map(p => fonte.pessoa(p.id)));
    const perfis = todas.flatMap(p =>
      Object.entries(p.additional_attributes.social_profiles)
    );
    expect(perfis.length).toBeGreaterThan(0);
    perfis.forEach(([, usuario]) => expect(usuario).toBe(semAcento(usuario)));
    const insta = perfis.find(([rede]) => rede === 'instagram')[1];
    const linkedin = perfis.find(([rede]) => rede === 'linkedin')[1];
    expect(insta.startsWith('@')).toBe(true);
    expect(linkedin.startsWith('@')).toBe(false);
    expect(linkedin).toContain('-');
  });
});

describe('cards e notas fictícios', () => {
  it('os cards de uma mesma pessoa têm títulos diferentes', async () => {
    const todos = await Promise.all(amostra().map(p => fonte.cards(p.id)));
    todos.forEach(lista => {
      const titulos = lista.map(c => c.titulo);
      expect(new Set(titulos).size).toBe(titulos.length);
    });
    expect(todos.some(lista => lista.length > 1)).toBe(true);
  });

  it('as notas têm datas variadas, todas depois de a pessoa chegar', async () => {
    const DIA_EM_SEGUNDOS = 86_400;
    const base = amostra();
    const listas = await Promise.all(base.map(p => fonte.notas(p.id)));
    expect(listas.some(l => l.length > 1)).toBe(true);
    listas.forEach((lista, i) => {
      lista.forEach(nota =>
        expect(nota.quando).toBeGreaterThan(base[i].created_at)
      );
      const dias = lista.map(n => Math.floor(n.quando / DIA_EM_SEGUNDOS));
      expect(new Set(dias).size).toBe(lista.length);
    });
  });
});

// #3071 — as ações que vieram da ficha antiga também rodam na demonstração,
// só na memória.
describe('ações da ficha antiga na demonstração', () => {
  it('bloquear e desbloquear trocam o bloqueio', async () => {
    expect((await fonte.bloquear(ID_CLIENTE_COMPLETO)).blocked).toBe(true);
    expect((await fonte.desbloquear(ID_CLIENTE_COMPLETO)).blocked).toBe(false);
  });

  it('marcar "não quer mensagens" põe a recusa manual, e liberar a tira', async () => {
    const marcada = await fonte.marcarNaoQuer(ID_NUNCA_CONVERSOU);
    expect(marcada.opted_out_at).toBeTruthy();
    expect(marcada.opt_out_source).toBe('manual');
    expect(
      (await fonte.liberarMensagens(ID_NUNCA_CONVERSOU)).opted_out_at
    ).toBeNull();
  });

  it('alterar etiquetas põe e tira só o que mudou, sem diferenciar maiúscula', async () => {
    const antes = (await fonte.pessoa(ID_CLIENTE_COMPLETO)).labels;
    const pessoa = await fonte.alterarEtiquetas(ID_CLIENTE_COMPLETO, {
      por: ['nova', 'NOVA'],
      tirar: antes.slice(0, 1).map(nome => nome.toUpperCase()),
    });
    expect(pessoa.labels).toEqual([...antes.slice(1), 'nova']);
  });

  it('apagar nota tira só ela', async () => {
    const [primeira, ...resto] = await fonte.notas(ID_CLIENTE_COMPLETO);
    await fonte.apagarNota(ID_CLIENTE_COMPLETO, primeira.id);
    expect(await fonte.notas(ID_CLIENTE_COMPLETO)).toEqual(resto);
  });

  it('apagar some com a pessoa', async () => {
    await fonte.apagar(ID_NUNCA_CONVERSOU);
    expect(await fonte.pessoa(ID_NUNCA_CONVERSOU)).toBeNull();
  });

  it('juntar: a outra some, e as conversas e etiquetas dela vêm para a que fica', async () => {
    const antes = await fonte.conversas(ID_CLIENTE_COMPLETO);
    const daOutra = await fonte.conversas(ID_RECUSOU_MANUAL);
    const outra = await fonte.pessoa(ID_RECUSOU_MANUAL);
    const junta = await fonte.juntar(ID_CLIENTE_COMPLETO, ID_RECUSOU_MANUAL);
    expect(await fonte.pessoa(ID_RECUSOU_MANUAL)).toBeNull();
    expect(await fonte.conversas(ID_CLIENTE_COMPLETO)).toHaveLength(
      antes.length + daOutra.length
    );
    outra.labels.forEach(etiqueta => expect(junta.labels).toContain(etiqueta));
  });

  it('buscar pessoas acha pelo nome sem acento e tira a própria pessoa', async () => {
    const alguem = pessoas()[0];
    const primeiroNome = alguem.name.split(' ')[0];
    const achadas = await fonte.buscarPessoas(primeiroNome, alguem.id);
    expect(achadas.map(({ id }) => id)).not.toContain(alguem.id);
    achadas.forEach(item =>
      expect(semAcento(item.name).toLowerCase()).toContain(
        semAcento(primeiroNome).toLowerCase()
      )
    );
  });

  it('as etiquetas da conta vêm com a cor', async () => {
    const etiquetas = await fonte.etiquetasDaConta();
    expect(etiquetas.length).toBeGreaterThan(0);
    etiquetas.forEach(item => expect(item.cor).toBeTruthy());
  });
});
