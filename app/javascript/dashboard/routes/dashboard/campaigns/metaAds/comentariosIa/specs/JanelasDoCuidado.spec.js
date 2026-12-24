import { mount } from '@vue/test-utils';
import { nextTick } from 'vue';
import { createI18n } from 'vue-i18n';
import ptBR from 'dashboard/i18n/locale/pt_BR/metaAdsComentariosIa.json';
import CuidarAjustes from '../CuidarAjustes.vue';
import JanelaDaTela from '../JanelaDaTela.vue';
import MandarNoPrivado from '../MandarNoPrivado.vue';
import ResponderComentario from '../ResponderComentario.vue';
import { SO_SEGUIDOR } from '../caminhoDoPrivado';
import { painelDoCuidado, rede } from './painelDoCuidado';

// #4059: as janelas de Cuidar dos comentários (responder e mandar no privado) e os ajustes do post.
vi.mock('dashboard/composables', () => ({ useAlert: vi.fn() }));
vi.mock('dashboard/composables/store', () => ({
  useMapGetter: () => ({ value: false }),
}));
HTMLDialogElement.prototype.showModal = vi.fn();
HTMLDialogElement.prototype.close = vi.fn();

const AGENTE = { Quem: 'Ana', quem: 'Ana', deQuem: 'de Ana' };
const montadas = [];
const montar = (componente, props, { teleporte = false, ...opcoes } = {}) => {
  const wrapper = mount(componente, {
    props,
    ...opcoes,
    global: {
      plugins: [
        createI18n({
          legacy: false,
          locale: 'pt_BR',
          messages: { pt_BR: ptBR },
        }),
      ],
      stubs: { teleport: !teleporte },
    },
  });
  montadas.push(wrapper);
  return wrapper;
};
afterEach(() => montadas.splice(0).forEach(wrapper => wrapper.unmount()));

const item = (extra = {}) => ({
  id: '1',
  network: 'instagram',
  author: 'lu',
  text: 'TIME',
  ...extra,
});

describe('MandarNoPrivado', () => {
  const abrir = (data = {}, props = {}) =>
    montar(MandarNoPrivado, {
      data: painelDoCuidado({ message: 'Oi! Aqui está o e-book.', ...data }),
      item: item(),
      nome: '@lu',
      agente: AGENTE,
      ...props,
    });

  it('para várias: o número no texto e no botão, sem citar uma pessoa', () => {
    const wrapper = abrir({}, { pessoas: 12 });
    expect(wrapper.text()).toContain('As 12 pessoas recebem assim:');
    expect(wrapper.text()).toContain('Oi! Aqui está o e-book.');
    expect(wrapper.text()).toContain('Depois de mandar, não dá para apagar.');
    expect(wrapper.text()).not.toContain('@lu');
    expect(wrapper.find('[data-ia-mandar-confirmar]').text()).toBe(
      'Mandar para as 12'
    );
  });

  it('o arquivo e o botão aparecem como a pessoa recebe', () => {
    const wrapper = abrir({
      file: { name: 'e.pdf' },
      button: { title: 'Ver catálogo', url: 'https://loja.com' },
    });
    const mensagem = wrapper.find('[data-ia-mandar-mensagem]').text();
    expect(mensagem).toContain('Ver catálogo');
    expect(mensagem).toContain(ptBR.META_ADS_COMMENTS_AI.ARQUIVO.OPEN);
  });

  it('só para quem segue: mostra o convite, que é o que chega primeiro', () => {
    const convite = {
      delivery: SO_SEGUIDOR,
      path_texts: { opening: 'Oi! Toque aqui.', opening_button: 'Quero' },
    };
    const wrapper = abrir({ ...convite, file: { name: 'e.pdf' } });
    expect(wrapper.find('[data-ia-mandar-mensagem]').text()).toContain(
      'Oi! Toque aqui.'
    );
    expect(wrapper.text()).toContain(
      'A pessoa segue você, toca no botão e recebe o material.'
    );
    expect(abrir(convite).text()).toContain(
      'A pessoa segue você, toca no botão e recebe a sua mensagem.'
    );
  });

  it('sem a escrita por IA, não promete que o agente troca palavras', () => {
    expect(abrir({ writes: false }).text()).not.toContain('trocar');
    expect(abrir({ writes: true }).text()).toContain(
      'Ana pode trocar algumas palavras'
    );
  });

  // Com o teleporte de verdade: o de mentira recria o botão a cada mudança, e o foco se perderia só no teste.
  it('o envio falhou: o erro é anunciado, e o foco fica no botão, que agora manda de novo', async () => {
    const wrapper = montar(
      MandarNoPrivado,
      {
        data: painelDoCuidado({ message: 'Oi!' }),
        item: item(),
        nome: '@lu',
        pessoas: 12,
        agente: AGENTE,
      },
      { teleporte: true }
    );
    const na = seletor => document.querySelector(`[data-ia-${seletor}]`);
    const botao = na('mandar-confirmar');
    botao.focus();
    botao.click();
    expect(wrapper.emitted('mandar')).toHaveLength(1);
    await wrapper.setProps({ indo: true });
    await wrapper.setProps({ indo: false, erro: true });

    expect(na('mandar-erro').getAttribute('role')).toBe('alert');
    expect(botao.textContent.trim()).toBe('Mandar de novo');
    expect(document.activeElement).toBe(botao);
  });

  it('falta o material: pede ele; "Continuar sem ele" não manda a mensagem que o promete, quem escreve é a dona', async () => {
    const wrapper = abrir({}, { faltaOMaterial: true });
    expect(wrapper.text()).toContain(
      'Sem o arquivo ou o link, você escreve o que @lu vai receber.'
    );
    await wrapper.find('[data-ia-mandar-colocar]').trigger('click');
    expect(wrapper.emitted('colocar')).toHaveLength(1);

    await wrapper.find('[data-ia-mandar-sem-ele]').trigger('click');
    expect(wrapper.text()).not.toContain('Oi! Aqui está o e-book.');
    // A mensagem passa a ser a do cuidado: dito na frase de cima, não em letra pequena.
    expect(wrapper.text()).toContain('@lu e quem pedir depois vão receber.');
    expect(wrapper.text()).toContain('Te mandei no privado!');
    const campo = wrapper.find('[data-ia-mandar-campo]');
    const problema = () => wrapper.find('[data-ia-mandar-problema]');
    expect(campo.element.value).toBe('');
    expect(problema().exists()).toBe(false);

    await wrapper.find('[data-ia-mandar-confirmar]').trigger('click');
    expect(wrapper.emitted('mandar')).toBeUndefined();
    expect(problema().text()).toBe('Escreva a mensagem primeiro.');

    // A rede conta bytes: 600 letras com acento já passam de 1.000.
    await campo.setValue('é'.repeat(600));
    expect(problema().text()).toContain('longa demais');
    await wrapper.find('[data-ia-mandar-confirmar]').trigger('click');
    expect(wrapper.emitted('mandar')).toBeUndefined();

    await campo.setValue(' Oi! O curso abre em março. ');
    expect(problema().exists()).toBe(false);
    await wrapper.find('[data-ia-mandar-confirmar]').trigger('click');
    expect(wrapper.emitted('mandar')).toEqual([['Oi! O curso abre em março.']]);

    // Guardada a mensagem, o cuidado já não pede o material: a janela não troca o campo pela prévia no meio do envio.
    await wrapper.setProps({ faltaOMaterial: false, indo: true });
    expect(wrapper.find('[data-ia-mandar-campo]').exists()).toBe(true);
  });

  it('sem o material, no "só para quem me segue": diz que chega a quem seguir', async () => {
    const wrapper = abrir({ delivery: SO_SEGUIDOR }, { faltaOMaterial: true });
    await wrapper.find('[data-ia-mandar-sem-ele]').trigger('click');
    expect(wrapper.text()).toContain('vão receber quando seguirem você.');
  });
});

describe('ResponderComentario', () => {
  const abrir = (props = {}, comentario = {}) =>
    montar(ResponderComentario, {
      item: item(comentario),
      nome: '@lu',
      ...props,
    });
  const campo = wrapper => wrapper.find('[data-ia-responder-campo]');

  it('diz onde aparece, no post ou no anúncio', () => {
    expect(abrir().find('[data-ia-responder-dica]').text()).toBe(
      'Aparece no post, para todo mundo.'
    );
    expect(
      abrir({ noAnuncio: true }).find('[data-ia-responder-dica]').text()
    ).toBe('Aparece no anúncio, para todo mundo.');
  });

  it('quem não recebe mais no privado: o exemplo pede para chamar, na rede certa', () => {
    const exemplo = (rede_, props) =>
      campo(abrir(props, { network: rede_ })).attributes('placeholder');
    expect(exemplo('instagram', { pedeODirect: true })).toContain('no Direct');
    expect(exemplo('facebook', { pedeODirect: true })).toContain(
      'no Messenger'
    );
    expect(exemplo('instagram')).toBe('Escreva sua resposta');
  });

  // Com o teleporte de verdade: o de mentira recria o campo a cada mudança, e o foco se perderia só no teste.
  it('vazio + Enviar: foco no campo e o porquê, que some ao escrever', async () => {
    const wrapper = montar(
      ResponderComentario,
      { item: item(), nome: '@lu' },
      { teleporte: true }
    );
    const na = seletor => document.querySelector(`[data-ia-${seletor}]`);
    na('responder-enviar').click();
    await nextTick();
    expect(na('responder-dica').getAttribute('role')).toBe('alert');
    expect(document.activeElement).toBe(na('responder-campo'));
    expect(wrapper.emitted('enviar')).toBeUndefined();

    na('responder-campo').value = 'Oi';
    na('responder-campo').dispatchEvent(new Event('input'));
    await nextTick();
    expect(na('responder-dica').getAttribute('role')).toBeNull();
    na('responder-enviar').click();
    expect(wrapper.emitted('enviar')).toHaveLength(1);
  });

  it.each([
    ['nao_saiu', 'Enviar de novo', 'enviar'],
    ['caiu', 'Entrar e enviar', 'entrar'],
    ['nao_entrou', 'Entrar e enviar', 'entrar'],
    ['sem_pagina', 'Entrar e enviar', 'entrar'],
    ['caiu_fora', 'Conectar o Instagram', 'entrar'],
    ['sem_acesso', 'Copiar o link', null],
    ['sem_permissao', 'Copiar o link', null],
    ['enviando', 'Enviando…', null],
  ])('%s: "%s"', async (estado, rotulo, evento) => {
    const wrapper = abrir({ estado, modelValue: 'Tem sim' });
    const botao = wrapper.find('[data-ia-responder-enviar]');
    expect(botao.text()).toBe(rotulo);
    expect(wrapper.find('[data-ia-responder-aviso]').exists()).toBe(
      estado !== 'enviando'
    );
    await botao.trigger('click');
    ['enviar', 'entrar'].forEach(nome =>
      expect(Boolean(wrapper.emitted(nome))).toBe(nome === evento)
    );
  });
});

describe('JanelaDaTela', () => {
  it('Esc pede para fechar, e o foco volta a quem abriu', async () => {
    const quem = document.createElement('button');
    document.body.append(quem);
    quem.focus();
    const wrapper = montar(
      JanelaDaTela,
      { titulo: 'Responder' },
      { attachTo: document.body }
    );
    await wrapper.find('dialog').trigger('cancel');
    expect(wrapper.emitted('fechar')).toHaveLength(1);
    document.activeElement.blur();
    wrapper.unmount();
    montadas.pop();
    expect(document.activeElement).toBe(quem);
    quem.remove();
  });
});

describe('CuidarAjustes', () => {
  const abrir = (data = {}, props = {}) =>
    montar(CuidarAjustes, {
      data: painelDoCuidado({
        care: 'on',
        modes: ['comment', 'private'],
        message: 'Oi!',
        ...data,
      }),
      agente: AGENTE,
      nomesDe: ({ author }) => ({ Nome: `@${author}`, nome: `@${author}` }),
      ...props,
    });
  const linha = (wrapper, qual) => wrapper.find(`[data-ia-ajuste="${qual}"]`);

  it('cada linha diz como está hoje', () => {
    const wrapper = abrir({
      to_see: [item({ kind: 'older' })],
    });
    expect(linha(wrapper, 'mensagem').text()).toContain('Oi!');
    expect(linha(wrapper, 'quem').text()).toContain(
      'Ana, no comentário e no privado'
    );
    expect(linha(wrapper, 'outros').text()).toContain(
      '1 sem resposta há mais de 7 dias'
    );
    expect(linha(wrapper, 'pausar').text()).toContain(
      'O post continua no ar. Só Ana para de responder.'
    );
  });

  it('só no comentário não há material para mudar; sem agente, diz', () => {
    const wrapper = abrir({
      modes: ['comment'],
      responders: [rede({ agente: null })],
    });
    expect(linha(wrapper, 'mensagem').exists()).toBe(false);
    expect(linha(wrapper, 'quem').text()).toContain('Sem um agente');
  });

  it('"Outros comentários": três grupos, com a ação de cada um', async () => {
    const wrapper = abrir(
      {
        to_see: [
          item({ id: 'a', kind: 'older' }),
          item({ id: 'b', kind: 'older', read: true, waiting: false }),
        ],
        hidden: [item({ id: 'c' })],
      },
      { outros: true }
    );
    expect(
      wrapper.findAll('[data-ia-outros] h2').map(titulo => titulo.text())
    ).toEqual([
      'Sem resposta há mais de 7 dias',
      'Não pediam resposta',
      'Escondidos por Ana',
    ]);
    await wrapper.find('[data-ia-linha="a"]').trigger('click');
    expect(wrapper.emitted('fazer')[0][0]).toMatchObject({
      id: 'a',
      acao: 'responder',
    });
    await wrapper.find('[data-ia-outros="escondidos"] button').trigger('click');
    expect(wrapper.emitted('mostrar')[0][0].id).toBe('c');
  });
});
