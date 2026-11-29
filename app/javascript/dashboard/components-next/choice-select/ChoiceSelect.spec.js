import { defineComponent } from 'vue';
import { mount } from '@vue/test-utils';
import ChoiceSelect from './ChoiceSelect.vue';

const options = [
  { value: '', label: 'Usar padrão da conta' },
  { value: 'pt_BR', label: 'Português (Brasil)' },
  { value: 'es', label: 'Español' },
];

let wrapper;

const mountSelect = (modelValue = 'pt_BR', extra = {}) =>
  mount(ChoiceSelect, {
    props: {
      options,
      modelValue,
      ariaLabel: 'Idioma preferido',
      ...extra,
      'onUpdate:modelValue': value => wrapper.setProps({ modelValue: value }),
    },
    attachTo: document.body,
  });

// O jsdom não implementa rolagem; no navegador o componente rola até a opção ativa.
beforeAll(() => {
  Element.prototype.scrollIntoView = vi.fn();
});

afterEach(() => wrapper?.unmount());

describe('ChoiceSelect', () => {
  // #3273 — a variante `campo` dá ao botão a cara do campo de texto do formulário; sem ela, nada muda.
  it('sem variante, mantém a aparência de sempre', () => {
    wrapper = mountSelect();
    const classes = wrapper.get('[role="combobox"]').classes();
    expect(classes).toEqual(
      expect.arrayContaining([
        'h-10',
        'rounded-lg',
        'bg-n-alpha-black2',
        'text-sm',
      ])
    );
    expect(classes).not.toContain('min-h-11');
  });

  it('variante campo: 44 px, cantos xl, texto base, fundo sólido e o contorno do campo', () => {
    wrapper = mountSelect('pt_BR', { variante: 'campo' });
    const classes = wrapper.get('[role="combobox"]').classes();
    expect(classes).toEqual(
      expect.arrayContaining([
        'min-h-11',
        'rounded-xl',
        'text-base',
        'bg-n-solid-1',
        'outline-1',
        'outline-n-slate-7',
      ])
    );
    expect(classes).not.toEqual(expect.arrayContaining(['h-10']));
    ['rounded-lg', 'bg-n-alpha-black2', 'text-sm'].forEach(classe =>
      expect(classes).not.toContain(classe)
    );
  });

  it('variante campo inválida ganha o anel vermelho mais grosso', () => {
    wrapper = mountSelect('pt_BR', { variante: 'campo', invalid: true });
    const classes = wrapper.get('[role="combobox"]').classes();
    expect(classes).toEqual(
      expect.arrayContaining(['outline-2', 'outline-n-ruby-9'])
    );
    expect(classes).not.toContain('outline-n-slate-7');
  });

  it('não usa select nativo e mostra a opção escolhida', () => {
    wrapper = mountSelect();
    expect(wrapper.find('select').exists()).toBe(false);
    const trigger = wrapper.get('[role="combobox"]');
    expect(trigger.text()).toBe('Português (Brasil)');
    expect(trigger.attributes('aria-expanded')).toBe('false');
    expect(trigger.attributes('aria-label')).toBe('Idioma preferido');
  });

  it('abre pela API abrir, focada e na opção escolhida, sem clique simulado', async () => {
    wrapper = mountSelect();
    const trigger = wrapper.get('[role="combobox"]');
    wrapper.vm.abrir();
    await wrapper.vm.$nextTick();
    expect(trigger.attributes('aria-expanded')).toBe('true');
    expect(trigger.attributes('aria-activedescendant')).toMatch(/option-1$/);
    expect(document.activeElement).toBe(trigger.element);
    expect(wrapper.emitted('update:modelValue')).toBeUndefined();
  });

  it('abrir não faz nada desabilitado', async () => {
    wrapper = mountSelect('pt_BR', { disabled: true });
    wrapper.vm.abrir();
    await wrapper.vm.$nextTick();
    expect(wrapper.get('[role="combobox"]').attributes('aria-expanded')).toBe(
      'false'
    );
  });

  it('dá ao botão o id pedido, para um <label for> visível', () => {
    wrapper = mountSelect('pt_BR', { triggerId: 'campo-idioma' });
    expect(wrapper.get('[role="combobox"]').attributes('id')).toBe(
      'campo-idioma'
    );
  });

  it('abre com seta para baixo na opção escolhida e confirma com Enter', async () => {
    wrapper = mountSelect();
    const trigger = wrapper.get('[role="combobox"]');
    await trigger.trigger('keydown', { key: 'ArrowDown' });
    expect(trigger.attributes('aria-expanded')).toBe('true');
    expect(trigger.attributes('aria-activedescendant')).toMatch(/option-1$/);

    await trigger.trigger('keydown', { key: 'ArrowDown' });
    await trigger.trigger('keydown', { key: 'Enter' });

    expect(wrapper.emitted('update:modelValue')).toEqual([['es']]);
    expect(trigger.attributes('aria-expanded')).toBe('false');
  });

  it('escolhe a opção vazia sem desmarcar ao clicar de novo na mesma', async () => {
    wrapper = mountSelect('');
    await wrapper.get('[role="combobox"]').trigger('click');
    await wrapper.findAll('[role="option"]')[0].trigger('click');
    expect(wrapper.emitted('update:modelValue')).toBeUndefined();

    await wrapper.get('[role="combobox"]').trigger('click');
    await wrapper.findAll('[role="option"]')[1].trigger('click');
    expect(wrapper.emitted('update:modelValue')).toEqual([['pt_BR']]);
  });

  it('fecha com Escape sem mudar a escolha', async () => {
    wrapper = mountSelect();
    const trigger = wrapper.get('[role="combobox"]');
    await trigger.trigger('keydown', { key: 'ArrowDown' });
    await trigger.trigger('keydown', { key: 'Escape' });
    expect(trigger.attributes('aria-expanded')).toBe('false');
    expect(wrapper.emitted('update:modelValue')).toBeUndefined();
  });

  it('Esc com a lista aberta não chega aos atalhos da página', async () => {
    wrapper = mountSelect();
    const onDocumentKeydown = vi.fn();
    document.addEventListener('keydown', onDocumentKeydown);
    const escapes = () =>
      onDocumentKeydown.mock.calls.filter(([event]) => event.key === 'Escape');
    const trigger = wrapper.get('[role="combobox"]');
    await trigger.trigger('keydown', { key: 'ArrowDown' });
    await trigger.trigger('keydown', { key: 'Escape' });
    expect(escapes()).toHaveLength(0);

    await trigger.trigger('keydown', { key: 'Escape' });
    expect(escapes()).toHaveLength(1);
    document.removeEventListener('keydown', onDocumentKeydown);
  });

  it('cancela o clique na opção para um label em volta não reabrir a lista', async () => {
    wrapper = mountSelect();
    await wrapper.get('[role="combobox"]').trigger('click');
    const click = new MouseEvent('click', { bubbles: true, cancelable: true });
    wrapper.findAll('[role="option"]')[2].element.dispatchEvent(click);
    expect(click.defaultPrevented).toBe(true);
  });

  it('acha a opção digitando o começo, sem acento', async () => {
    wrapper = mountSelect();
    const trigger = wrapper.get('[role="combobox"]');
    await trigger.trigger('keydown', { key: 'e' });
    expect(trigger.attributes('aria-activedescendant')).toMatch(/option-2$/);
  });

  it('emite change com o valor novo depois de atualizar o modelo', async () => {
    wrapper = mountSelect();
    await wrapper.get('[role="combobox"]').trigger('click');
    await wrapper.findAll('[role="option"]')[2].trigger('click');
    expect(wrapper.emitted('update:modelValue')).toEqual([['es']]);
    expect(wrapper.emitted('change')).toEqual([['es']]);
  });

  it('não escolhe opção desabilitada e a anuncia como desabilitada', async () => {
    wrapper = mountSelect('pt_BR', {
      options: [
        { value: 'a', label: 'Alfa' },
        { value: 'b', label: 'Beta', disabled: true },
        { value: 'c', label: 'Gama' },
      ],
      modelValue: 'a',
    });
    const trigger = wrapper.get('[role="combobox"]');
    await trigger.trigger('click');
    const optionEls = wrapper.findAll('[role="option"]');
    expect(optionEls[1].attributes('aria-disabled')).toBe('true');
    await optionEls[1].trigger('click');
    expect(wrapper.emitted('update:modelValue')).toBeUndefined();

    await trigger.trigger('keydown', { key: 'ArrowDown' });
    expect(trigger.attributes('aria-activedescendant')).toMatch(/option-2$/);
  });

  it('mostra o motivo de uma opção desabilitada, ligado à opção', async () => {
    wrapper = mountSelect('a', {
      options: [
        { value: 'a', label: 'Alfa' },
        {
          value: 'b',
          label: 'Beta',
          disabled: true,
          hint: 'Acima do seu acesso',
        },
      ],
    });
    await wrapper.get('[role="combobox"]').trigger('click');
    const [plain, locked] = wrapper.findAll('[role="option"]');
    expect(plain.attributes('aria-describedby')).toBeUndefined();
    const hintId = locked.attributes('aria-describedby');
    expect(wrapper.get(`[id="${hintId}"]`).text()).toBe('Acima do seu acesso');
    expect(locked.attributes('aria-disabled')).toBe('true');
  });

  it('aceita valor numérico, null e booleano como o select nativo', async () => {
    wrapper = mountSelect(null, {
      options: [
        { value: null, label: 'Ninguém' },
        { value: 7, label: 'Ana' },
      ],
    });
    const trigger = wrapper.get('[role="combobox"]');
    expect(trigger.text()).toBe('Ninguém');
    await trigger.trigger('click');
    await wrapper.findAll('[role="option"]')[1].trigger('click');
    expect(wrapper.emitted('update:modelValue')).toEqual([[7]]);

    await wrapper.setProps({ modelValue: '7' });
    expect(trigger.text()).toBe('Ana');

    await wrapper.setProps({
      options: [
        { value: true, label: 'Ligado' },
        { value: false, label: 'Desligado' },
      ],
      modelValue: false,
    });
    expect(trigger.text()).toBe('Desligado');
  });

  it('mostra o placeholder quando nenhuma opção corresponde', () => {
    wrapper = mountSelect('', {
      options: [{ value: 'x', label: 'Xis' }],
      placeholder: 'Escolha',
    });
    expect(wrapper.get('[role="combobox"]').text()).toBe('Escolha');
  });

  it('agrupa as opções com rótulo de grupo acessível', async () => {
    wrapper = mountSelect('09:00', {
      options: [],
      groups: [
        { label: 'Manhã', options: [{ value: '09:00', label: '09:00' }] },
        { label: 'Tarde', options: [{ value: '14:00', label: '14:00' }] },
      ],
    });
    const trigger = wrapper.get('[role="combobox"]');
    expect(trigger.text()).toBe('09:00');
    const groupEls = wrapper.findAll('[role="group"]');
    expect(groupEls).toHaveLength(2);
    const labelId = groupEls[1].attributes('aria-labelledby');
    expect(wrapper.get(`[id="${labelId}"]`).text()).toBe('Tarde');

    await trigger.trigger('keydown', { key: 'ArrowDown' });
    await trigger.trigger('keydown', { key: 'ArrowDown' });
    await trigger.trigger('keydown', { key: 'Enter' });
    expect(wrapper.emitted('update:modelValue')).toEqual([['14:00']]);
  });

  it('marca inválido e desabilitado para leitor de tela', () => {
    wrapper = mountSelect('pt_BR', { invalid: true, disabled: true });
    const trigger = wrapper.get('[role="combobox"]');
    expect(trigger.attributes('aria-invalid')).toBe('true');
    expect(trigger.attributes('disabled')).toBeDefined();
  });

  it('largura estável pela maior opção, como o select nativo, sem mínimo fixo', () => {
    wrapper = mountSelect('es', { placeholder: 'Escolha um idioma' });
    expect(wrapper.classes()).not.toContain('min-w-40');
    // Rótulos invisíveis empilhados na mesma célula dão ao botão a largura
    // da maior opção; a escolhida não faz o campo encolher nem crescer.
    const medidas = wrapper
      .findAll('[data-medida]')
      .map(medida => medida.text());
    expect(medidas).toEqual([
      'Escolha um idioma',
      'Usar padrão da conta',
      'Português (Brasil)',
      'Español',
    ]);
    wrapper
      .findAll('[data-medida]')
      .forEach(medida => expect(medida.attributes('aria-hidden')).toBe('true'));
  });

  it('mesmo fundo, texto e peso dos campos do design system', async () => {
    wrapper = mountSelect();
    const trigger = wrapper.get('[role="combobox"]');
    expect(trigger.classes()).toContain('bg-n-alpha-black2');
    expect(trigger.classes()).toContain('font-normal');
    expect(trigger.classes()).toContain('text-sm');
    await wrapper.setProps({ compact: true });
    expect(trigger.classes()).toContain('text-sm');
    expect(trigger.classes()).not.toContain('text-xs');
  });

  describe('rolagem com a lista aberta', () => {
    // O botão no lugar `topo` da tela; a rolagem de verdade muda esse lugar.
    const botaoEm = (trigger, lugar) => {
      trigger.element.getBoundingClientRect = () => ({
        top: lugar.topo,
        bottom: lugar.topo + 40,
        left: 30,
        right: 230,
        width: 200,
        height: 40,
      });
    };

    it('rolagem que tira o botão do lugar fecha, como o select nativo; a da lista não', async () => {
      wrapper = mountSelect();
      const trigger = wrapper.get('[role="combobox"]');
      const lugar = { topo: 100 };
      botaoEm(trigger, lugar);
      await trigger.trigger('click');
      // O botão já saiu do lugar: só a origem da rolagem (a própria lista)
      // segura a lista aberta.
      lugar.topo = 60;
      wrapper
        .get('[role="listbox"]')
        .element.dispatchEvent(new Event('scroll'));
      await wrapper.vm.$nextTick();
      expect(trigger.attributes('aria-expanded')).toBe('true');

      document.dispatchEvent(new Event('scroll'));
      await wrapper.vm.$nextTick();
      expect(trigger.attributes('aria-expanded')).toBe('false');
    });

    // #2927: o foco (clique no rótulo, Tab) rola a tela para mostrar o botão e
    // só então a lista abre. O navegador entrega o evento dessa rolagem um
    // quadro depois, com a lista já aberta e o botão no mesmo lugar em que ela
    // foi posicionada: não é motivo para fechar.
    it('o evento de uma rolagem anterior à abertura não fecha a lista', async () => {
      wrapper = mountSelect();
      const trigger = wrapper.get('[role="combobox"]');
      botaoEm(trigger, { topo: 100 });
      await trigger.trigger('click');

      document.dispatchEvent(new Event('scroll'));
      await wrapper.vm.$nextTick();
      expect(trigger.attributes('aria-expanded')).toBe('true');
    });
  });

  it('clique no vazio da lista não tira o foco do campo', async () => {
    wrapper = mountSelect();
    await wrapper.get('[role="combobox"]').trigger('click');
    const pointerdown = new Event('pointerdown', {
      bubbles: true,
      cancelable: true,
    });
    wrapper.get('[role="listbox"]').element.dispatchEvent(pointerdown);
    expect(pointerdown.defaultPrevented).toBe(true);
  });

  it('altura padrão de 40 px como os campos, área de toque de 44 px', () => {
    wrapper = mountSelect();
    const trigger = wrapper.get('[role="combobox"]');
    expect(trigger.classes()).toContain('h-10');
    expect(trigger.classes()).toContain('before:-inset-y-0.5');
    expect(trigger.classes()).not.toContain('min-h-11');
  });

  it('versão compacta de 32 px mantém área de toque de 44 px', () => {
    wrapper = mountSelect('pt_BR', { compact: true });
    const trigger = wrapper.get('[role="combobox"]');
    expect(trigger.classes()).toContain('h-8');
    expect(trigger.classes()).toContain('before:-inset-y-1.5');
    expect(trigger.classes()).not.toContain('h-10');
  });

  // #2754: a escolha longa quebra linha no botão fechado em vez de virar "…".
  it('wrapSelected deixa o texto escolhido quebrar linha e a altura crescer', () => {
    wrapper = mountSelect('pt_BR', { wrapSelected: true });
    const trigger = wrapper.get('[role="combobox"]');
    expect(trigger.classes()).toContain('min-h-10');
    expect(trigger.classes()).not.toContain('h-10');
    expect(trigger.find('.break-words').exists()).toBe(true);
    expect(trigger.find('.truncate').exists()).toBe(false);
  });

  it('sem wrapSelected, o texto escolhido continua cortado numa linha', () => {
    wrapper = mountSelect();
    expect(wrapper.get('[role="combobox"]').find('.truncate').exists()).toBe(
      true
    );
  });

  it('expõe o valor de cada opção em data-value (motor de vídeo da Central)', async () => {
    wrapper = mountSelect('pt_BR', {
      options: [
        { value: null, label: 'Ninguém' },
        { value: 7, label: 'Ana' },
        { value: 'ses:1', label: 'desnorteada.test' },
      ],
    });
    await wrapper.get('[role="combobox"]').trigger('click');
    const valores = wrapper
      .findAll('[role="option"]')
      .map(option => option.attributes('data-value'));
    expect(valores).toEqual(['null', '7', 'ses:1']);
  });

  it('opções da lista continuam com 44 px', async () => {
    wrapper = mountSelect();
    await wrapper.get('[role="combobox"]').trigger('click');
    expect(wrapper.findAll('[role="option"]')[0].classes()).toContain(
      'min-h-11'
    );
  });

  it('rótulo curto no botão e busca por outro texto (ex.: país do telefone)', async () => {
    wrapper = mountSelect('BR', {
      options: [
        {
          value: 'AR',
          label: '🇦🇷 Argentina (+54)',
          shortLabel: '🇦🇷 +54',
          searchLabel: 'Argentina',
        },
        {
          value: 'BR',
          label: '🇧🇷 Brasil (+55)',
          shortLabel: '🇧🇷 +55',
          searchLabel: 'Brasil',
        },
      ],
    });
    const trigger = wrapper.get('[role="combobox"]');
    expect(trigger.text()).toBe('🇧🇷 +55');
    expect(wrapper.findAll('[role="option"]')[0].text()).toBe(
      '🇦🇷 Argentina (+54)'
    );
    await trigger.trigger('keydown', { key: 'a' });
    await trigger.trigger('keydown', { key: 'Enter' });
    expect(wrapper.props('modelValue')).toBe('AR');
    expect(trigger.text()).toBe('🇦🇷 +54');
  });

  describe('lista na camada do topo (Popover API)', () => {
    const { showPopover, hidePopover } = HTMLElement.prototype;

    beforeEach(() => {
      HTMLElement.prototype.showPopover = vi.fn();
      HTMLElement.prototype.hidePopover = vi.fn();
    });

    afterEach(() => {
      HTMLElement.prototype.showPopover = showPopover;
      HTMLElement.prototype.hidePopover = hidePopover;
    });

    it('mostra a lista como popover ao abrir e esconde ao fechar', async () => {
      wrapper = mountSelect();
      const list = wrapper.get('[role="listbox"]');
      expect(list.attributes('popover')).toBe('manual');

      await wrapper.get('[role="combobox"]').trigger('click');
      expect(HTMLElement.prototype.showPopover).toHaveBeenCalledTimes(1);
      expect(HTMLElement.prototype.showPopover.mock.contexts[0]).toBe(
        list.element
      );

      await wrapper
        .get('[role="combobox"]')
        .trigger('keydown', { key: 'Escape' });
      expect(HTMLElement.prototype.hidePopover).toHaveBeenCalledTimes(1);
      expect(HTMLElement.prototype.hidePopover.mock.contexts[0]).toBe(
        list.element
      );
    });

    it('posiciona a lista pelo botão, com a largura mínima dele', async () => {
      wrapper = mountSelect();
      const trigger = wrapper.get('[role="combobox"]');
      trigger.element.getBoundingClientRect = () => ({
        top: 100,
        bottom: 140,
        left: 30,
        right: 230,
        width: 200,
        height: 40,
      });
      await trigger.trigger('click');
      const { style } = wrapper.get('[role="listbox"]').element;
      expect(style.top).toBe('144px');
      expect(style.left).toBe('30px');
      expect(style.minWidth).toBe('200px');
      expect(style.maxHeight).toBe('334px');
    });

    it('com muitas opções, corta a última visível ao meio para mostrar que há mais', async () => {
      const nove = Array.from({ length: 9 }, (_, index) => ({
        value: `v${index}`,
        label: `Opção ${index}`,
      }));
      wrapper = mountSelect('v0', { options: nove });
      await wrapper.get('[role="combobox"]').trigger('click');
      // 9 opções não cabem em 334: sete inteiras e meia (4 + 7 × 44 + 22).
      expect(wrapper.get('[role="listbox"]').element.style.maxHeight).toBe(
        '334px'
      );
    });

    describe('com a janela baixa', () => {
      const { innerHeight } = window;
      const manyOptions = Array.from({ length: 12 }, (_, index) => ({
        value: `v${index}`,
        label: `Opção ${index}`,
      }));
      const openAt = async (top, height) => {
        window.innerHeight = height;
        wrapper = mountSelect('v0', { options: manyOptions });
        const trigger = wrapper.get('[role="combobox"]');
        trigger.element.getBoundingClientRect = () => ({
          top,
          bottom: top + 40,
          left: 30,
          right: 230,
          width: 200,
          height: 40,
        });
        await trigger.trigger('click');
        return wrapper.get('[role="listbox"]').element.style;
      };

      afterEach(() => {
        window.innerHeight = innerHeight;
      });

      it('abre para cima e limita a altura ao espaço disponível', async () => {
        // 560 px de janela: 280 em cima, 240 embaixo; 12 opções não cabem.
        const style = await openAt(280, 560);
        expect(style.top).toBe('');
        expect(style.bottom).toBe('284px');
        // 268 de espaço; para no meio da 6ª opção: 4 + 5 × 44 + 22.
        expect(style.maxHeight).toBe('246px');
      });

      it('abre para baixo e limita a altura ao espaço disponível', async () => {
        // 560 px de janela: 320 embaixo, 200 em cima; fica embaixo, com a margem.
        const style = await openAt(200, 560);
        expect(style.bottom).toBe('');
        expect(style.top).toBe('244px');
        // 308 de espaço; para no meio da 7ª opção: 4 + 6 × 44 + 22.
        expect(style.maxHeight).toBe('290px');
      });
    });
  });

  it('sem Popover API, abre e fecha sem erro', async () => {
    expect(HTMLElement.prototype.showPopover).toBeUndefined();
    wrapper = mountSelect();
    await wrapper.get('[role="combobox"]').trigger('click');
    expect(wrapper.get('[role="listbox"]').isVisible()).toBe(true);
    await wrapper.findAll('[role="option"]')[2].trigger('click');
    expect(wrapper.get('[role="listbox"]').isVisible()).toBe(false);
    expect(wrapper.emitted('update:modelValue')).toEqual([['es']]);
  });

  it('clique fora fecha; clique na lista não conta como fora', async () => {
    wrapper = mountSelect();
    const trigger = wrapper.get('[role="combobox"]');
    await trigger.trigger('click');
    const list = wrapper.get('[role="listbox"]');
    await list.trigger('pointerdown');
    await list.trigger('click');
    expect(trigger.attributes('aria-expanded')).toBe('true');

    // O onClickOutside ignora cliques no mesmo ciclo do anterior.
    await new Promise(resolve => {
      setTimeout(resolve);
    });
    const outside = document.createElement('div');
    document.body.appendChild(outside);
    outside.dispatchEvent(new Event('pointerdown', { bubbles: true }));
    outside.dispatchEvent(new MouseEvent('click', { bubbles: true }));
    await wrapper.vm.$nextTick();
    expect(trigger.attributes('aria-expanded')).toBe('false');
    outside.remove();
  });

  describe('dentro de <label>', () => {
    let host;
    const mountInLabel = () => {
      const Host = defineComponent({
        components: { ChoiceSelect },
        data: () => ({ value: 'pt_BR', options, rotulo: 'Idioma' }),
        template: `
          <label>
            <span class="rotulo">{{ rotulo }}</span>
            <ChoiceSelect v-model="value" :options="options" aria-label="Idioma" />
          </label>`,
      });
      host = mount(Host, { attachTo: document.body });
    };

    afterEach(() => host?.unmount());

    it('clicar numa opção seleciona e não reabre a lista', async () => {
      mountInLabel();
      const trigger = host.get('[role="combobox"]');
      await trigger.trigger('click');
      expect(trigger.attributes('aria-expanded')).toBe('true');
      // O Vue ignora um evento do mesmo milissegundo em que o handler foi
      // montado; espera o relógio andar, como num clique de verdade.
      await new Promise(resolve => {
        setTimeout(resolve, 2);
      });

      // O jsdom trata a lista (tabindex) como conteúdo interativo e não ativa o
      // label; o Chrome ativa. O contrato é o clique sair cancelado.
      const click = new MouseEvent('click', {
        bubbles: true,
        cancelable: true,
      });
      host.findAll('[role="option"]')[2].element.dispatchEvent(click);
      await host.vm.$nextTick();
      expect(click.defaultPrevented).toBe(true);
      expect(host.vm.value).toBe('es');
      expect(trigger.attributes('aria-expanded')).toBe('false');
    });

    it('com a lista aberta, clicar no rótulo fecha (e não fecha-e-reabre)', async () => {
      mountInLabel();
      const trigger = host.get('[role="combobox"]');
      await trigger.trigger('click');
      await new Promise(resolve => {
        setTimeout(resolve, 2);
      });
      const rotulo = host.get('.rotulo');
      rotulo.element.dispatchEvent(new Event('pointerdown', { bubbles: true }));
      await rotulo.trigger('click');
      expect(trigger.attributes('aria-expanded')).toBe('false');
    });

    it('clicar no texto do rótulo abre a lista, como no select', async () => {
      mountInLabel();
      await host.get('.rotulo').trigger('click');
      expect(host.get('[role="combobox"]').attributes('aria-expanded')).toBe(
        'true'
      );
    });
  });

  // #2202: fitSelected é opt-in. Sem a prop, a largura e a posição da lista são as de sempre.
  describe('fitSelected (#2202)', () => {
    const CANTO_DIREITO = {
      top: 100,
      bottom: 140,
      left: 300,
      right: 380,
      width: 80,
      height: 40,
    };
    const abrirNoCanto = async extra => {
      wrapper = mountSelect('pt_BR', extra);
      const trigger = wrapper.get('[role="combobox"]');
      trigger.element.getBoundingClientRect = () => CANTO_DIREITO;
      await trigger.trigger('click');
      return wrapper.get('[role="listbox"]').element.style;
    };
    let larguraDaJanela;
    beforeEach(() => {
      larguraDaJanela = window.innerWidth;
      window.innerWidth = 390;
    });
    afterEach(() => {
      window.innerWidth = larguraDaJanela;
    });

    it('sem a prop: mede todas as opções e a lista sai pela esquerda do botão, como antes', async () => {
      const style = await abrirNoCanto();
      const medidas = wrapper.findAll('[data-medida]').map(m => m.text());
      expect(medidas).toEqual(options.map(option => option.label));
      expect(style.left).toBe('300px');
      expect(style.right).toBe('');
      expect(style.maxWidth).toBe('82px');
    });

    it('com a prop: mede só o texto escolhido', async () => {
      await abrirNoCanto({ fitSelected: true });
      const medidas = wrapper.findAll('[data-medida]').map(m => m.text());
      expect(medidas).toEqual(['Português (Brasil)']);
    });

    it('com a prop, no canto direito: a lista se alinha pela direita do botão', async () => {
      const style = await abrirNoCanto({ fitSelected: true });
      expect(style.left).toBe('');
      expect(style.right).toBe('10px');
      expect(style.maxWidth).toBe('372px');
    });

    it('com a prop e espaço à direita: a lista sai pela esquerda do botão', async () => {
      wrapper = mountSelect('pt_BR', { fitSelected: true });
      const trigger = wrapper.get('[role="combobox"]');
      trigger.element.getBoundingClientRect = () => ({
        ...CANTO_DIREITO,
        left: 20,
        right: 100,
      });
      await trigger.trigger('click');
      const { style } = wrapper.get('[role="listbox"]').element;
      expect(style.left).toBe('20px');
      expect(style.right).toBe('');
    });
  });
});
