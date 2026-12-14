import MessageFormatter from 'shared/helpers/MessageFormatter';
import {
  acharMarcacoes,
  comNomes,
  corNoBalao,
  filtrarPessoas,
  marcacoesDoTexto,
  prepararPessoas,
} from '../marcacoes';

// Pessoas, números e códigos inventados.
const pessoa = (numero, name, telefone = `+551190000000${numero}`) => ({
  id: `10000000000000${numero}@lid`,
  name,
  phone_number: telefone,
});
const repetido = ({ nome, final }) => `${nome} (final ${final})`;
const preparar = (...lista) => prepararPessoas(lista, repetido);
const rotulos = lista => lista.map(({ rotulo }) => rotulo);

describe('prepararPessoas', () => {
  it('põe em ordem alfabética, com quem só tem telefone no fim', () => {
    expect(
      rotulos(
        preparar(pessoa(1, null), pessoa(2, 'Édson'), pessoa(3, 'Bruno Lima'))
      )
    ).toEqual(['@Bruno Lima', '@Édson', '@+55 11 90000-0001']);
  });

  it('nome repetido leva o fim do telefone, com ou sem acento', () => {
    expect(
      rotulos(
        preparar(
          pessoa(1, 'Ana Souza'),
          pessoa(2, 'ana souzá'),
          pessoa(3, 'Ana')
        )
      )
    ).toEqual(['@Ana', '@Ana Souza (final 0001)', '@ana souzá (final 0002)']);
  });

  it('nome repetido sem telefone fica só com o nome', () => {
    expect(rotulos(preparar(pessoa(1, 'Ana', null), pessoa(2, 'Ana')))).toEqual(
      ['@Ana', '@Ana (final 0002)']
    );
  });

  it('rótulo que ainda ficaria igual ganha um número, sempre o mesmo para a mesma pessoa', () => {
    const [um, dois] = [pessoa(1, 'Ana', null), pessoa(2, 'Ana', null)];
    [preparar(um, dois), preparar(dois, um)].forEach(lista =>
      expect(Object.fromEntries(lista.map(p => [p.rotulo, p.id]))).toEqual({
        '@Ana': um.id,
        '@Ana (2)': dois.id,
      })
    );
    const mesmoFinal = [pessoa(3, 'Bia'), pessoa(4, 'Bia', '+5521900000003')];
    expect(rotulos(preparar(...mesmoFinal)).sort()).toEqual([
      '@Bia (final 0003)',
      '@Bia (final 0003) (2)',
    ]);
  });

  it('tira do texto os sinais de formatação, e mostra o nome como é', () => {
    const [ana] = preparar(pessoa(1, '*Ana* _Souza_ <b>'));

    expect(ana).toMatchObject({
      nome: '*Ana* _Souza_ <b>',
      rotulo: '@Ana Souza b',
    });
    expect(rotulos(preparar(pessoa(2, '***')))).toEqual(['@+55 11 90000-0002']);
    expect(preparar(pessoa(3, '***', null))).toEqual([]);
  });
});

describe('o nome que a conversa mostra (#3743)', () => {
  // Como o servidor manda: `name` é o que a conversa mostra, `salvo_como` o guardado quando é outro, `nome_no_grupo` só busca.
  const com = (numero, name, extras) => ({
    ...pessoa(numero, name),
    ...extras,
  });
  const lista = preparar(
    com(1, 'Críscian Lima', { salvo_como: 'Marcos Antigo AKAD' }),
    com(2, 'Bia Souza Loja', { nome_no_grupo: 'bia souza' }),
    pessoa(3, 'Cristina Dias'),
    pessoa(4, 'Davi'),
    com(5, 'Ana', { salvo_como: 'Mariana Alves' }),
    pessoa(6, 'Bacris Rocha'),
    com(7, 'Maria de Souza', { nome_no_grupo: 'Maria Souza' }),
    com(8, 'Bela', { salvo_como: 'Anabela Costa' })
  );
  const achar = busca => filtrarPessoas(lista, busca).map(({ nome }) => nome);

  it('mostra o nome que o servidor escolheu, com o guardado embaixo', () => {
    expect(lista.map(({ nome, salvoComo }) => [nome, salvoComo])).toEqual([
      ['Ana', 'Mariana Alves'],
      ['Bacris Rocha', ''],
      ['Bela', 'Anabela Costa'],
      ['Bia Souza Loja', ''],
      ['Críscian Lima', 'Marcos Antigo AKAD'],
      ['Cristina Dias', ''],
      ['Davi', ''],
      ['Maria de Souza', ''],
    ]);
    expect(lista[4].rotulo).toBe('@Críscian Lima');
  });

  it('acha a pessoa por todos os nomes, sem acento, e primeiro quem começa com o que foi digitado', () => {
    expect(achar('crisc')).toEqual(['Críscian Lima']);
    expect(achar('cris')).toEqual([
      'Críscian Lima',
      'Cristina Dias',
      'Bacris Rocha',
    ]);
    expect(achar('lima')).toEqual(['Críscian Lima']);
    expect(achar('ana')).toEqual(['Ana', 'Bela']);
    expect(achar('mariana')).toEqual(['Ana']);
    expect(achar('marcos')).toEqual(['Críscian Lima']);
    expect(achar('maria souza')).toEqual(['Maria de Souza']);
    expect(achar('anabela')).toEqual(['Bela']);
    expect(achar('zeca')).toEqual([]);
  });

  it('dois com o mesmo nome na conversa entram na mensagem com o fim do telefone', () => {
    const iguais = preparar(
      com(1, 'Ana', { salvo_como: 'Mariana Alves' }),
      pessoa(2, 'Ana')
    );
    expect(rotulos(iguais)).toEqual(['@Ana (final 0001)', '@Ana (final 0002)']);
  });
});

describe('filtrarPessoas', () => {
  const lista = preparar(
    pessoa(1, 'Mariana Alves'),
    pessoa(2, 'Carlos Ana'),
    pessoa(3, 'Ána Souza')
  );
  const achar = busca => filtrarPessoas(lista, busca).map(({ nome }) => nome);

  it('ignora acento e mostra primeiro quem começa com o que foi digitado', () => {
    expect(achar('ana')).toEqual(['Ána Souza', 'Carlos Ana', 'Mariana Alves']);
  });

  it('acha pelo telefone, e sem busca mostra todos', () => {
    expect(achar('0000-0002')).toEqual(['Carlos Ana']);
    expect(achar(' ')).toHaveLength(3);
    expect(achar('zeca')).toEqual([]);
  });

  it('número no meio de um texto, ou curto, não procura no telefone', () => {
    expect(['0h', 'carlos 0', '00', '0 0'].flatMap(achar)).toEqual([]);
    expect(achar('+55 (11) 90000-0002')).toEqual(['Carlos Ana']);
  });
});

describe('acharMarcacoes', () => {
  const achar = (texto, ...nomes) =>
    acharMarcacoes(texto, nomes).map(([de, ate]) => texto.slice(de, ate));

  it('acha no começo e depois de espaço, o nome mais longo primeiro', () => {
    expect(achar('@Ana, @Ana Souza!\n@Ana', '@Ana', '@Ana Souza')).toEqual([
      '@Ana',
      '@Ana Souza',
      '@Ana',
    ]);
  });

  // A mesma lista do spec do servidor (Waha::MarcacaoNoGrupo).
  it.each([
    'e-mail@Ana',
    '@Anabela',
    '@Ana2',
    '(@Ana)',
    '**@Ana** oi',
    '*oi @Ana*',
    '`@Ana`',
    '@Ana\\_',
    '@@Ana',
    'sem nada',
  ])('não marca em %s', texto => {
    expect(achar(texto, '@Ana')).toEqual([]);
  });
});

describe('marcacoesDoTexto', () => {
  const escolhidas = [
    { id: '1@lid', rotulo: '@Ana' },
    { id: '2@lid', rotulo: '@Bruno' },
  ];

  it('manda só quem continua inteiro no texto, uma vez cada', () => {
    expect(marcacoesDoTexto('@Ana e @Brun, @Ana', escolhidas)).toEqual([
      { id: '1@lid', text: '@Ana' },
    ]);
    expect(marcacoesDoTexto('', escolhidas)).toEqual([]);
  });
});

describe('corNoBalao', () => {
  const marcacoes = [{ id: '1@lid', text: '@Ana' }];

  it('pinta o nome e mantém o resto do balão', () => {
    expect(corNoBalao('<p>oi @Ana, <strong>veja</strong></p>', marcacoes)).toBe(
      '<p>oi <span class="text-n-blue-11 font-medium">@Ana</span>, <strong>veja</strong></p>'
    );
  });

  it('sem marcação, devolve o mesmo HTML', () => {
    const html = '<p>oi @Ana<br></p>';
    [undefined, null, [], 'texto', [null], [{ text: 5 }]].forEach(nenhuma =>
      expect(corNoBalao(html, nenhuma)).toBe(html)
    );
  });

  it('nome vindo de fora nunca vira HTML', () => {
    const nome = '@<img src=x onerror=alert(1)>';
    const html = corNoBalao('<p>@&lt;img src=x onerror=alert(1)&gt; oi</p>', [
      { id: '1@lid', text: nome },
    ]);

    expect(html).not.toContain('<img');
    expect(html).toContain('&lt;img src=x onerror=alert(1)&gt;</span>');
  });

  it.each(["D'Ávila & Filhos", 'João 🌻 #1 - 2. 3) (c)', '1. Primeiro -- x'])(
    'acha %s no texto que o balão formatou',
    name => {
      const [{ id, rotulo }] = preparar(pessoa(1, name));
      const { formattedMessage } = new MessageFormatter(`**oi** ${rotulo} ok`);

      const balao = document.createElement('div');
      balao.innerHTML = formattedMessage;
      const antes = balao.textContent;
      balao.innerHTML = corNoBalao(formattedMessage, [{ id, text: rotulo }]);

      expect(balao.querySelectorAll('span')).toHaveLength(1);
      expect(balao.textContent).toBe(antes);
    }
  );

  it('telefone não quebra no meio', () => {
    expect(
      corNoBalao('<p>@+55 11 90000-0001</p>', [
        { id: '1@lid', text: '@+55 11 90000-0001' },
      ])
    ).toContain('whitespace-nowrap');
  });
});

// #3329: a que chega do WhatsApp traz o número, e o servidor grava de quem ele é.
describe('comNomes', () => {
  const ana = { id: '100000000000001@lid', text: '@Ana Souza' };
  const bruno = { id: '5511900000002@c.us', text: '@Bruno' };
  const ler = texto => comNomes(texto, [ana, bruno]);

  it.each([
    ['@100000000000001 pode ver?', '@Ana Souza pode ver?'],
    ['@100000000000001', '@Ana Souza'],
    ['oi @5511900000002, e @100000000000001.', 'oi @Bruno, e @Ana Souza.'],
    ['@100000000000001 @100000000000001', '@Ana Souza @Ana Souza'],
    ['(@100000000000001) oi,@5511900000002', '(@Ana Souza) oi,@Bruno'],
    ['**@100000000000001** _@5511900000002_', '**@Ana Souza** _@Bruno_'],
    ['linha\n@100000000000001\nfim', 'linha\n@Ana Souza\nfim'],
  ])('%j vira %j', (recebido, esperado) => {
    expect(ler(recebido)).toBe(esperado);
  });

  it.each([
    'o código é 100000000000001',
    '@100000000000003 não está no grupo',
    '@1000000000000011 tem um número a mais',
    '@10000000000000',
    '@100000000000001x',
    'ana@100000000000001',
    'ana@exemplo.com @ 100000000000001',
    '',
  ])('não muda: %j', texto => {
    expect(ler(texto)).toBe(texto);
  });

  it('sem marcação, ou com uma que não serve, o texto é o mesmo', () => {
    const texto = '@100000000000001 oi';
    [undefined, null, [], 'x', [null], [{ id: '', text: '@A' }]].forEach(
      nenhuma => expect(comNomes(texto, nenhuma)).toBe(texto)
    );
    expect(comNomes(null, [ana])).toBeNull();
  });
});

describe('corNoBalao com endereço no nome', () => {
  const texto = '@Ana - loja.com.br veja loja.com.br e @Bia';
  const balao = text => {
    const alvo = document.createElement('div');
    const { formattedMessage } = new MessageFormatter(texto);
    alvo.innerHTML = corNoBalao(formattedMessage, [{ id: '1@lid', text }]);
    return alvo;
  };

  it('o nome fica azul e sem link; o endereço do texto continua link', () => {
    const alvo = balao('@Ana - loja.com.br');
    expect(alvo.querySelector('span').textContent).toBe('@Ana - loja.com.br');
    expect(alvo.querySelectorAll('a')).toHaveLength(1);
    expect(alvo.textContent.trim()).toBe(texto);
  });

  it('marcação sem endereço não mexe em link nenhum', () => {
    expect(balao('@Bia').querySelectorAll('a')).toHaveLength(2);
  });
});

describe('corNoBalao na que chegou do WhatsApp', () => {
  const marcacoes = [{ id: '1@lid', text: '@Ana' }];
  const azuis = (html, opcoes) =>
    corNoBalao(html, marcacoes, opcoes).split('<span').length - 1;

  it('pinta também o nome colado em sinal, que na escrita no painel não marca ninguém', () => {
    const html = '<p>(@Ana) oi,@Ana _@Ana_</p>';
    expect(azuis(html, { doWhatsapp: true })).toBe(3);
    expect(azuis(html)).toBe(0);
    expect(azuis('<p>x@Ana @Anabela</p>', { doWhatsapp: true })).toBe(0);
  });
});
