<script setup>
// Escolha única do produto. Não usamos <select> nativo: a lista dele ignora o design
// system e muda de navegador para navegador. Teclado segue o padrão WAI-ARIA
// "select-only combobox" (dashboard/helper/choiceKeys.js). Portado do ChoiceSelect do Bio.
//
// A lista é um popover manual (Popover API): fica na camada do topo, acima de
// modal <dialog> e fora do corte de overflow das seções, e continua no DOM do
// componente — dentro do dialog, então não fica inerte. A posição é fixa,
// calculada do botão. Sem Popover API (jsdom), o v-show cuida da visibilidade.
import { computed, nextTick, ref, useId, useTemplateRef, watch } from 'vue';
import { onClickOutside, useEventListener } from '@vueuse/core';
import {
  choiceKeyAction,
  isChoiceList,
  sameChoice,
  typeaheadIndex,
} from 'dashboard/helper/choiceKeys';

const props = defineProps({
  // { value, label, disabled?, hint?, shortLabel?, searchLabel? }. value pode
  // ser string, número, booleano ou null. hint: uma linha embaixo do rótulo,
  // ligada por aria-describedby (ex.: por que a opção está desabilitada).
  // shortLabel: o que o botão mostra quando a opção está escolhida (ex.:
  // "🇧🇷 +55"); searchLabel: o texto que a busca por digitação compara (ex.:
  // "Brasil"). Sem eles, vale o label.
  options: { type: Array, default: () => [], validator: isChoiceList },
  // Alternativa a `options`, como <optgroup>: [{ label, options: [...] }].
  groups: {
    type: Array,
    default: () => [],
    validator: groups =>
      groups.every(
        group =>
          'label' in group &&
          Array.isArray(group.options) &&
          isChoiceList(group.options)
      ),
  },
  ariaLabel: { type: String, required: true },
  placeholder: { type: String, default: '' },
  disabled: { type: Boolean, default: false },
  invalid: { type: Boolean, default: false },
  // Altura menor (h-8, como o Input small) para barras de filtro; a área de
  // toque continua com 44 px. A largura, nos dois tamanhos, é a da maior opção
  // (como no select nativo), a menos que quem usa defina outra.
  compact: { type: Boolean, default: false },
  // id do botão, para um <label for> visível de quem usa apontar para o campo.
  triggerId: { type: String, default: undefined },
  // id do aviso de erro (ou ajuda) visível que fala deste campo; o botão o
  // anuncia por aria-describedby, como o Input faz com a mensagem dele.
  describedBy: { type: String, default: undefined },
  // Largura só do texto mostrado agora, em vez da maior opção, e a lista se
  // alinha pela direita do botão quando à direita não cabe (#2202: "Recentes ▾"
  // e "Filtrar ▾" no topo estreito da lista de conversas). Sem a prop, nada muda.
  fitSelected: { type: Boolean, default: false },
  // O texto escolhido quebra linha no botão fechado, em vez de ser cortado com
  // "…", e a altura cresce com ele (#2754: a condição longa em 390 px). Sem a
  // prop, nada muda.
  wrapSelected: { type: Boolean, default: false },
  // #3273 — `campo`: o botão com a cara do campo de texto dos formulários do
  // agente contratado (dashboard/routes/dashboard/autonomia/agentes/utils/
  // campo.js): 44 px, cantos xl, texto base, fundo sólido e o mesmo contorno.
  // Sem a prop, nada muda (sem padrão declarado: os snapshots com o stub do
  // componente continuam iguais).
  variante: {
    type: String,
    default: undefined,
    validator: v => v === 'campo',
  },
  // #3901 — com `groups`, um ✓ por grupo: os valores escolhidos dos outros
  // grupos (ex.: o período no "Filtrar ▾", ao lado do status, que é o
  // modelValue). O leitor de tela ouve "marcado" (aria-checked); "selecionado"
  // continua só no modelValue, como pede a listbox de escolha única. Sem a
  // prop, nada muda.
  // Sem default: os stubs dos testes de outras telas continuam iguais.
  marcadas: { type: Array, default: undefined },
  // #3901 — selo no botão fechado, depois do texto (ex.: "1" filtro ligado).
  // Sem a prop, nada muda.
  selo: { type: String, default: undefined },
  // #3901 — altura máxima da lista aberta, em px, para um menu que precisa
  // caber inteiro (o "Filtrar ▾" com as seções). Sem a prop, 334 px.
  alturaMaxima: { type: Number, default: undefined },
});

// Como o @change do select nativo: só quando a escolha muda, já com o
// modelo atualizado.
const emit = defineEmits(['change']);

// String antes de Boolean: '' continua '' em vez de virar true.
const modelValue = defineModel({
  type: [String, Number, Boolean],
  default: '',
});

const TYPEAHEAD_MS = 600;
// Sete opções e meia: com mais opções, a de baixo aparece cortada ao meio, o
// sinal de que a lista continua (4 px é o respiro do topo, py-1).
const LIST_MAX_HEIGHT = 334;
const OPTION_HEIGHT = 44;
const LIST_PADDING_TOP = 4;
const LIST_GAP = 4;
const VIEWPORT_MARGIN = 8;
// Com fitSelected: abaixo desta largura livre à direita, a lista se alinha pela
// direita do botão (se do outro lado sobra mais).
const LIST_MIN_WIDTH = 224;

const id = useId();
const listId = `${id}-list`;
const optionId = index => `${id}-option-${index}`;
const groupLabelId = index => `${id}-group-${index}`;
const hintId = index => `${id}-hint-${index}`;
const labelId = index => `${id}-label-${index}`;

const root = useTemplateRef('root');
const trigger = useTemplateRef('trigger');
const list = useTemplateRef('list');

const campo = computed(() => props.variante === 'campo');
// Altura dos campos do design system (h-10; compacto h-8). O pseudo-elemento
// leva a área de toque a 44 px nos dois.
const classesPadrao = computed(() => [
  'rounded-lg bg-n-alpha-black2 outline-1',
  props.compact
    ? 'h-8 px-3 text-sm before:-inset-y-1.5'
    : [
        'px-3 text-sm before:-inset-y-0.5',
        props.wrapSelected ? 'min-h-10 py-2' : 'h-10',
      ],
  props.invalid
    ? 'outline-n-ruby-9 focus-visible:outline-n-ruby-9'
    : 'outline-n-weak hover:enabled:outline-n-slate-6 focus-visible:outline-n-brand',
]);
// Já tem 44 px: a área de toque é o próprio botão.
const classesDoCampo = computed(() => [
  'min-h-11 px-3 py-2 rounded-xl text-base bg-n-solid-1',
  props.invalid
    ? 'outline-2 outline-n-ruby-9 focus-visible:outline-n-ruby-9'
    : 'outline-1 outline-n-slate-7 focus-visible:outline-n-brand',
]);

const isOpen = ref(false);
const active = ref(-1);
const listStyle = ref({});
// Onde o botão estava quando a lista foi posicionada (ver `triggerMoved`).
let placedAt = null;
const typed = { text: '', at: 0, from: -1 };

// Seções da lista: um grupo por <optgroup>, ou uma seção sem rótulo.
// `index` é a posição na lista achatada, usada pelo teclado.
const sections = computed(() => {
  let index = 0;
  const withIndex = options =>
    options.map(option => {
      const item = { option, index };
      index += 1;
      return item;
    });
  if (!props.groups.length)
    return [{ label: '', items: withIndex(props.options) }];
  return props.groups.map(group => ({
    label: group.label,
    items: withIndex(group.options),
  }));
});
const flatOptions = computed(() =>
  sections.value.flatMap(section => section.items.map(item => item.option))
);
const disabledFlags = computed(() =>
  flatOptions.value.map(option => Boolean(option.disabled))
);

const selected = computed(() =>
  flatOptions.value.findIndex(option =>
    sameChoice(option.value, modelValue.value)
  )
);
const marcada = index =>
  index === selected.value ||
  props.marcadas?.some(valor =>
    sameChoice(flatOptions.value[index]?.value, valor)
  );
const textoNoBotao = option => option.shortLabel ?? option.label;
const selectedLabel = computed(() => {
  const option = flatOptions.value[selected.value];
  return option ? textoNoBotao(option) : props.placeholder;
});
// Todos os textos que o botão pode mostrar: medidos invisíveis na mesma célula,
// dão ao campo a largura do maior, estável como a do select nativo.
const medidas = computed(() =>
  props.fitSelected
    ? [selectedLabel.value].filter(Boolean)
    : [props.placeholder, ...flatOptions.value.map(textoNoBotao)].filter(
        Boolean
      )
);
// O <label> em volta, se houver: clicar nele com a lista aberta fecha pelo
// próprio botão (ativação do label), sem o clique-fora fechar antes e o botão
// reabrir em seguida.
const ownLabel = computed(() => root.value?.closest('label') ?? null);

// Quando nem todas as opções cabem, a altura para no meio de uma opção: uma
// linha cortada mostra que há mais embaixo. Com grupos, os rótulos mudam o
// passo das linhas, então a altura fica como está.
const halfRowHeight = limit => {
  const content = flatOptions.value.length * OPTION_HEIGHT + LIST_PADDING_TOP;
  if (props.groups.length || content <= limit) return limit;
  const half = OPTION_HEIGHT / 2;
  const rows = Math.floor((limit - LIST_PADDING_TOP - half) / OPTION_HEIGHT);
  if (rows < 1) return limit;
  return LIST_PADDING_TOP + rows * OPTION_HEIGHT + half;
};

// Coordenadas da lista (position: fixed), a partir do botão. Largura mínima é a
// do botão; opções mais longas alargam a lista até a borda da tela. A altura é
// limitada ao espaço do lado escolhido: a lista fixa não volta rolando a página,
// então o que passasse da tela ficaria inalcançável.
const place = () => {
  const rect = trigger.value?.getBoundingClientRect();
  if (!rect) return;
  placedAt = { top: rect.top, left: rect.left };
  const below = window.innerHeight - rect.bottom;
  const spaceBelow = below - LIST_GAP - VIEWPORT_MARGIN;
  const spaceAbove = rect.top - LIST_GAP - VIEWPORT_MARGIN;
  const limite = props.alturaMaxima || LIST_MAX_HEIGHT;
  const needed = Math.min(limite, flatOptions.value.length * OPTION_HEIGHT);
  // Abre para cima só quando não cabe embaixo e há mais espaço em cima.
  const opensUpward = spaceBelow < needed && spaceAbove > spaceBelow;
  const space = opensUpward ? spaceAbove : spaceBelow;
  // Uma opção inteira no mínimo, mesmo em tela minúscula.
  const maxHeight = halfRowHeight(
    Math.max(OPTION_HEIGHT, Math.min(limite, space))
  );
  // Em RTL a lista se alinha pela direita do botão e cresce para a esquerda.
  // Com fitSelected, em LTR também, quando à direita não cabe a lista e do
  // outro lado sobra mais (#2202: "Filtrar ▾" no canto da tela do celular).
  const rtl = getComputedStyle(trigger.value).direction === 'rtl';
  const espacoADireita = window.innerWidth - rect.left - VIEWPORT_MARGIN;
  const espacoAEsquerda = rect.right - VIEWPORT_MARGIN;
  const alinhaPelaDireita =
    rtl ||
    (props.fitSelected &&
      espacoADireita < LIST_MIN_WIDTH &&
      espacoAEsquerda > espacoADireita);
  const horizontal = alinhaPelaDireita
    ? {
        right: `${window.innerWidth - rect.right}px`,
        maxWidth: `${rect.right - VIEWPORT_MARGIN}px`,
      }
    : {
        left: `${rect.left}px`,
        maxWidth: `${window.innerWidth - rect.left - VIEWPORT_MARGIN}px`,
      };
  listStyle.value = {
    ...horizontal,
    minWidth: `${rect.width}px`,
    maxHeight: `${maxHeight}px`,
    ...(opensUpward
      ? { bottom: `${window.innerHeight - rect.top + LIST_GAP}px` }
      : { top: `${rect.bottom + LIST_GAP}px` }),
  };
};

const show = index => {
  place();
  active.value = index;
  isOpen.value = true;
};

function close(focus = true) {
  isOpen.value = false;
  active.value = -1;
  if (focus) trigger.value?.focus({ preventScroll: true });
}

const commit = (index, focus = true) => {
  const option = flatOptions.value[index];
  if (option?.disabled) return;
  close(focus);
  if (!option || sameChoice(option.value, modelValue.value)) return;
  modelValue.value = option.value;
  emit('change', option.value);
};

const toggle = () => {
  if (props.disabled) return;
  if (isOpen.value) close();
  else show(selected.value >= 0 ? selected.value : 0);
};

const onTypeahead = event => {
  const now = Date.now();
  if (now - typed.at > TYPEAHEAD_MS) {
    typed.text = '';
    typed.from = isOpen.value ? active.value : selected.value;
  }
  typed.text += event.key;
  typed.at = now;
  const typingStart = isOpen.value ? active.value : selected.value;
  const from = typed.text.length === 1 ? typingStart : typed.from;
  // Rótulo vazio nunca casa: a busca por digitação pula as desabilitadas.
  const match = typeaheadIndex(
    flatOptions.value.map(option =>
      option.disabled ? '' : (option.searchLabel ?? option.label)
    ),
    typed.text,
    from
  );
  if (match >= 0) {
    if (isOpen.value) active.value = match;
    else show(match);
  }
};

const onKeydown = event => {
  if (props.disabled) return;
  const isModified = event.ctrlKey || event.metaKey || event.altKey;
  const isSpaceInsideTyping =
    event.key === ' ' && typed.text && Date.now() - typed.at <= TYPEAHEAD_MS;
  if (
    (event.key.length === 1 && !isModified && event.key !== ' ') ||
    isSpaceInsideTyping
  ) {
    event.preventDefault();
    onTypeahead(event);
    return;
  }
  const action = choiceKeyAction({
    key: event.key,
    altKey: event.altKey,
    open: isOpen.value,
    active: active.value,
    selected: selected.value,
    count: flatOptions.value.length,
    disabled: disabledFlags.value,
  });
  if (action.type === 'none') return;
  if (action.type === 'commit' && action.keepDefault) {
    if (disabledFlags.value[action.active]) close(false);
    else commit(action.active, false);
    return;
  }
  event.preventDefault();
  // Esc com a lista aberta só fecha a lista, como no popup do select nativo:
  // não chega aos atalhos da página (gaveta, modal), que fechariam junto.
  if (action.type === 'close' && isOpen.value) event.stopPropagation();
  if (action.type === 'open') show(action.active);
  else if (action.type === 'move') active.value = action.active;
  else if (action.type === 'commit' && disabledFlags.value[action.active])
    close();
  else if (action.type === 'commit') commit(action.active);
  else {
    // Como no select nativo, o Escape que fecha a lista para aqui: não chega
    // ao modal ou popover em volta, que fechariam junto.
    if (isOpen.value) event.stopPropagation();
    close();
  }
};

const onBlur = event => {
  if (isOpen.value && !root.value?.contains(event.relatedTarget)) close(false);
};

watch([isOpen, active], async () => {
  if (!isOpen.value || active.value < 0) return;
  await nextTick();
  list.value
    ?.querySelector(`[id="${optionId(active.value)}"]`)
    ?.scrollIntoView({ block: 'nearest' });
});

watch(
  isOpen,
  open => {
    if (open) list.value?.showPopover?.();
    else list.value?.hidePopover?.();
  },
  { flush: 'post' }
);

// Rolagem que tira o botão do lugar com a lista aberta fecha, como o select
// nativo (capture pega a rolagem das seções internas); assim a lista nunca
// fica solta, apontando para um botão que saiu da vista. A rolagem da própria
// lista não conta. Redimensionar só reposiciona.
// O botão precisa ter saído de onde estava quando a lista foi posicionada
// (#2927): o foco (clique no rótulo, Tab) rola a tela para mostrar o botão e
// só então a lista abre, mas o navegador entrega o evento dessa rolagem um
// quadro depois, com a lista já aberta. Fechar em qualquer rolagem fazia a
// lista abrir e fechar na hora.
const triggerMoved = () => {
  const rect = trigger.value?.getBoundingClientRect();
  return !rect || rect.top !== placedAt?.top || rect.left !== placedAt?.left;
};
const openWindow = () => (isOpen.value ? window : null);
useEventListener(
  openWindow,
  'scroll',
  event => {
    if (list.value?.contains(event.target) || !triggerMoved()) return;
    close(false);
  },
  { capture: true, passive: true }
);
useEventListener(openWindow, 'resize', place, { passive: true });

onClickOutside(
  root,
  () => {
    if (isOpen.value) close(false);
  },
  { ignore: [list, ownLabel] }
);

// Abre a lista por quem usa (ex.: um botão de texto que vira a escolha, #2138),
// sem simular clique: foca o botão e abre na opção escolhida, como o teclado.
const abrir = () => {
  if (props.disabled || isOpen.value) return;
  trigger.value?.focus({ preventScroll: true });
  show(selected.value >= 0 ? selected.value : 0);
};

defineExpose({ abrir });
</script>

<template>
  <div ref="root" class="grid grid-cols-[minmax(0,1fr)]">
    <!-- Grid de uma célula: o botão e as medidas invisíveis ocupam a mesma
         célula, e a coluna fica com a largura da maior (minmax(0, 1fr): cabe
         numa largura definida por quem usa e preenche a linha num formulário). -->
    <span
      v-for="(medida, indice) in medidas"
      :key="indice"
      data-medida
      aria-hidden="true"
      class="invisible h-0 overflow-hidden whitespace-nowrap pl-3 text-sm [grid-area:1/1]"
      :class="selo ? 'pr-16' : 'pr-9'"
    >
      {{ medida }}
    </span>
    <button
      :id="triggerId"
      ref="trigger"
      type="button"
      role="combobox"
      :aria-label="ariaLabel"
      aria-haspopup="listbox"
      :aria-expanded="isOpen"
      :aria-controls="listId"
      :aria-activedescendant="
        isOpen && active >= 0 ? optionId(active) : undefined
      "
      :aria-invalid="invalid || undefined"
      :aria-describedby="describedBy"
      :disabled="disabled"
      class="relative flex items-center justify-between w-full gap-2 [grid-area:1/1] text-start font-normal text-n-slate-12 outline -outline-offset-1 focus-visible:outline-2 disabled:cursor-not-allowed disabled:opacity-60 before:absolute before:inset-x-0"
      :class="campo ? classesDoCampo : classesPadrao"
      @click="toggle"
      @keydown="onKeydown"
      @blur="onBlur"
    >
      <span
        :class="[
          wrapSelected ? 'break-words' : 'truncate',
          { 'text-n-slate-10': selected < 0 },
        ]"
      >
        {{ selectedLabel }}
      </span>
      <span
        v-if="selo"
        data-selo
        class="flex-shrink-0 min-w-5 h-5 px-1.5 rounded-full bg-n-brand text-white text-xs font-semibold leading-5 text-center ms-auto"
      >
        {{ selo }}
      </span>
      <span
        class="flex-shrink-0 size-4 text-n-slate-11"
        :class="isOpen ? 'i-lucide-chevron-up' : 'i-lucide-chevron-down'"
        aria-hidden="true"
      />
    </button>
    <ul
      v-show="isOpen"
      :id="listId"
      ref="list"
      role="listbox"
      :aria-label="ariaLabel"
      tabindex="-1"
      popover="manual"
      class="reset-base fixed z-50 list-none px-0 py-1 m-0 overflow-y-auto border-0 rounded-lg shadow-lg inset-auto max-h-[20.875rem] bg-n-solid-2 text-n-slate-12 outline outline-1 outline-n-container"
      :style="listStyle"
      @pointerdown.prevent
      @click.prevent
    >
      <li
        v-for="(section, sectionIndex) in sections"
        :key="sectionIndex"
        role="none"
        :class="sectionIndex > 0 && 'border-t border-n-weak mt-1 pt-1'"
      >
        <div
          v-if="section.label"
          :id="groupLabelId(sectionIndex)"
          class="px-3 pt-2 pb-1 text-xs font-medium text-n-slate-11"
        >
          {{ section.label }}
        </div>
        <ul
          :role="section.label ? 'group' : 'none'"
          :aria-labelledby="
            section.label ? groupLabelId(sectionIndex) : undefined
          "
          class="reset-base p-0 m-0 list-none"
        >
          <li
            v-for="{ option, index } in section.items"
            :id="optionId(index)"
            :key="index"
            role="option"
            :data-value="String(option.value)"
            :aria-selected="index === selected"
            :aria-checked="marcadas?.length ? marcada(index) : undefined"
            :aria-disabled="option.disabled || undefined"
            :aria-labelledby="option.hint ? labelId(index) : undefined"
            :aria-describedby="option.hint ? hintId(index) : undefined"
            class="flex items-center justify-between gap-2 px-3 text-sm min-h-11"
            :class="{
              'bg-n-alpha-2': index === active,
              'font-medium': marcada(index),
              'cursor-pointer text-n-slate-12': !option.disabled,
              'cursor-not-allowed text-n-slate-10': option.disabled,
            }"
            @pointerdown.prevent
            @pointermove="active = index"
            @click.prevent="commit(index)"
          >
            <span class="flex flex-col min-w-0">
              <span :id="labelId(index)" class="truncate">{{
                option.label
              }}</span>
              <span
                v-if="option.hint"
                :id="hintId(index)"
                class="text-xs truncate text-n-slate-11"
              >
                {{ option.hint }}
              </span>
            </span>
            <span
              v-if="marcada(index)"
              class="flex-shrink-0 i-lucide-check size-4 text-n-slate-11"
              aria-hidden="true"
            />
          </li>
        </ul>
      </li>
    </ul>
  </div>
</template>
