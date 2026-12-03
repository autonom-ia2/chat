import MessageFormatter from 'shared/helpers/MessageFormatter';
import {
  acharMarcacoes,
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
