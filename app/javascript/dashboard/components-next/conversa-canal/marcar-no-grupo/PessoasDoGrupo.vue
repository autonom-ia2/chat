<script setup>
// As pessoas do grupo, na mesma lista que o @ da nota privada usa (#3329).
import { computed, onMounted, onUnmounted, ref, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import Avatar from 'next/avatar/Avatar.vue';
import CaretAnchoredPicker from 'dashboard/components-next/preview-picker/CaretAnchoredPicker.vue';
import { filtrarPessoas, pareceTelefone } from './marcacoes';

const props = defineProps({
  // O de useMarcarNoGrupo.
  grupo: { type: Object, required: true },
  caretPosition: { type: Object, default: null },
  searchKey: { type: String, default: '' },
});
// `close` leva o que foi digitado na busca, para voltar à mensagem.
const emit = defineEmits(['select', 'close', 'removeTrigger']);

const { t } = useI18n();
const SEGUIR = 'seguir';
const busca = ref(props.searchKey);

// O título da lista é HTML, e o nome vem de fora.
const semHtml = texto => {
  const no = document.createElement('span');
  no.textContent = texto;
  return no.innerHTML;
};

// Embaixo do nome: o do painel, quando a conversa mostra outro (#3743), e o telefone.
const embaixo = ({ nome, salvoComo, telefone }) =>
  [
    salvoComo &&
      t('CONVERSA_CANAL.MARCAR_NO_GRUPO.SALVO_COMO', { nome: salvoComo }),
    nome && telefone,
  ]
    .filter(Boolean)
    .join(' · ');

const carregada = computed(() => Boolean(props.grupo.pessoas));
const achadas = computed(() =>
  filtrarPessoas(props.grupo.pessoas || [], busca.value)
);
const ninguem = computed(() => carregada.value && !achadas.value.length);
// O grupo inteiro sem nome nem telefone que se possa mostrar: só com o código do WhatsApp, e ninguém falou ainda.
const semNinguem = computed(
  () => carregada.value && !props.grupo.pessoas.length
);

const itens = computed(() => {
  if (ninguem.value)
    return [{ id: SEGUIR, title: t('CONVERSA_CANAL.MARCAR_NO_GRUPO.SEGUIR') }];
  return achadas.value.map(pessoa => ({
    id: pessoa.id,
    pessoa,
    title: semHtml(pessoa.nome || pessoa.telefone),
    subtitle: semHtml(embaixo(pessoa)),
  }));
});

const resumo = computed(() => {
  if (!carregada.value || ninguem.value) return '';
  const n = achadas.value.length;
  return busca.value.trim()
    ? t('CONVERSA_CANAL.MARCAR_NO_GRUPO.ACHADAS', { n }, n)
    : t('CONVERSA_CANAL.MARCAR_NO_GRUPO.TOTAL', { n }, n);
});

const fechar = () => emit('close', busca.value);
const escolher = item =>
  item.id === SEGUIR ? fechar() : emit('select', item.pessoa);

const parar = evento => {
  evento.preventDefault();
  evento.stopImmediatePropagation();
};
const naLista = evento => evento.target.closest?.('[data-popover-content]');

const escutas = {
  // O primeiro toque fora só fecha a lista. Sem isso, o botão de enviar mandaria a mensagem sem marcar. Registrado antes
  // da lista, que também fecha no toque fora e deixaria o toque seguir.
  click: evento => {
    if (naLista(evento)) return;
    parar(evento);
    fechar();
  },
  // Antes do toque, o campo mudaria o cursor e fecharia a lista, e o que foi digitado na busca se perderia.
  mousedown: evento => {
    if (evento.button === 0 && !naLista(evento)) parar(evento);
  },
  // Enter com a lista ainda carregando: ela sai da frente, e a mensagem não espera.
  keydown: evento => {
    if (evento.key !== 'Enter' || evento.isComposing || carregada.value) return;
    parar(evento);
    fechar();
  },
};
Object.entries(escutas).forEach(([nome, ouvir]) =>
  window.addEventListener(nome, ouvir, true)
);
onUnmounted(() =>
  Object.entries(escutas).forEach(([nome, ouvir]) =>
    window.removeEventListener(nome, ouvir, true)
  )
);

onMounted(() => props.grupo.carregar());
// Não carregou: a lista sai da frente e o que foi digitado volta para a mensagem.
watch(
  () => props.grupo.falhou,
  falhou => falhou && fechar()
);
// Ninguém com esse nome e a pessoa seguiu a frase: não era para marcar. O espaço no meio de um telefone não conta.
watch(
  () =>
    ninguem.value && busca.value.endsWith(' ') && !pareceTelefone(busca.value),
  seguiu => seguiu && fechar()
);
</script>

<template>
  <p role="status" class="sr-only">{{ resumo }}</p>
  <CaretAnchoredPicker
    v-model:search="busca"
    :caret-position="caretPosition"
    :items="itens"
    :empty-label="t('CONVERSA_CANAL.MARCAR_NO_GRUPO.CARREGANDO')"
    :search-placeholder="t('CONVERSA_CANAL.MARCAR_NO_GRUPO.BUSCAR')"
    @select="escolher"
    @close="fechar"
    @remove-trigger="emit('removeTrigger')"
  >
    <template v-if="ninguem" #filters>
      <p role="status" class="px-2 pt-1 m-0 text-xs text-n-slate-11">
        {{
          semNinguem
            ? t('CONVERSA_CANAL.MARCAR_NO_GRUPO.GRUPO_SEM_NOMES')
            : t('CONVERSA_CANAL.MARCAR_NO_GRUPO.NINGUEM')
        }}
      </p>
    </template>
    <template #leading="{ item }">
      <Avatar
        v-if="item.pessoa"
        :name="item.pessoa.nome || item.pessoa.telefone"
        :size="36"
        rounded-full
        class="flex-shrink-0 text-n-slate-11"
      />
      <span
        v-else
        class="flex items-center justify-center flex-shrink-0 size-9"
      >
        <span
          class="i-lucide-pencil size-4 text-n-slate-11"
          aria-hidden="true"
        />
      </span>
    </template>
  </CaretAnchoredPicker>
</template>
