<script setup>
import { computed, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import { useAlert } from 'dashboard/composables';
import PaginaHeroi from './PaginaHeroi.vue';
import PostDoAgente from './PostDoAgente.vue';
import GavetaSabeDosComentarios from './GavetaSabeDosComentarios.vue';
import AgenteBotao from '../AgenteBotao.vue';
import CriarTipoDeAgente from '../criar/CriarTipoDeAgente.vue';
import { useCuidarDoPost } from '../../composables/useCuidarDoPost';
import { TRABALHANDO } from '../../utils/estadoDoAgente';
import { precisaDeVoce } from '../../utils/estadoDoMaterial';
import { nomeDaFonte } from '../../utils/pagina';

// #3306 — a página do agente que só responde comentários: de que posts ele cuida e o que ele sabe. Não fala de canal nem
// oferece escolher um. Ligar sem nenhum post abre "Qual post?"; escolhido o post, ele já sai ligado.
const props = defineProps({
  // `cuida`: [{ id, kind: 'post' | 'ad' }]
  agente: { type: Object, required: true },
  estado: { type: String, required: true },
  // Os materiais dele (autonomiaSources).
  fontes: { type: Array, default: () => [] },
  hrefLista: { type: String, required: true },
  podeGerenciar: { type: Boolean, default: false },
  itensMais: { type: Array, default: () => [] },
  alternando: { type: Boolean, default: false },
  // Liga o agente; espera gravar.
  ligar: { type: Function, required: true },
});
const emit = defineEmits(['voltarLista', 'alternar', 'mais', 'abrirPost']);

const { t } = useI18n();
const KEY = 'AGENTS.AGENTE_DO_POST.SO_COMENTARIOS.PAGINA';
const { comPosts, comAnuncios, lerCuidados, cuidarCom } = useCuidarDoPost();
const cuida = computed(() => props.agente.cuida || []);
const ligado = computed(
  () => props.agente.status === 'active' && props.agente.enabled === true
);
const parado = computed(() => !TRABALHANDO.includes(props.estado));
// Ligado e sem responder: os posts dele é que estão pausados.
const postsPausados = computed(
  () => parado.value && ligado.value && cuida.value.length > 0
);
const aviso = computed(() => {
  if (!cuida.value.length || !parado.value) return '';
  return t(`${KEY}.${postsPausados.value ? 'POSTS_PAUSADOS' : 'PARADO'}`, {
    nome: props.agente.name,
  });
});
const podeEscolher = computed(
  () => props.podeGerenciar && (comPosts.value || comAnuncios.value)
);

const mudando = ref(false);
const escolhendo = ref(false);
const escolher = () => {
  lerCuidados();
  escolhendo.value = true;
};
const cuidarDe = async alvo => {
  if (!cuida.value.length && !ligado.value) await props.ligar();
  await cuidarCom(props.agente.id, alvo);
};
const alternar = querLigar => {
  if (!querLigar) emit('alternar', false);
  else if (postsPausados.value) useAlert(aviso.value);
  else if (!cuida.value.length && podeEscolher.value) escolher();
  else emit('alternar', true);
};
</script>

<template>
  <PaginaHeroi
    :nome="agente.name"
    :foto="agente.avatar_url || ''"
    :estado="estado"
    :onde="t(`${KEY}.ONDE`)"
    :href-lista="hrefLista"
    :pode-gerenciar="podeGerenciar"
    :itens-mais="itensMais"
    :alternando="alternando"
    :rotulo-interruptor="t(`${KEY}.INTERRUPTOR`, { nome: agente.name })"
    @voltar-lista="emit('voltarLista')"
    @alternar="alternar"
    @mais="emit('mais', $event)"
  />
  <p
    v-if="aviso"
    data-parado
    class="flex items-start gap-3 p-4 m-0 text-sm leading-6 rounded-2xl bg-n-amber-2 ring-1 ring-inset ring-n-amber-6 text-n-slate-12"
  >
    <span
      class="i-lucide-triangle-alert size-5 shrink-0 text-n-amber-11"
      aria-hidden="true"
    />
    {{ aviso }}
  </p>
  <section
    data-so-comentarios
    class="flex flex-col shadow-sm divide-y rounded-2xl bg-n-solid-1 ring-1 ring-inset ring-n-weak dark:ring-n-slate-6 divide-n-weak"
  >
    <div data-linha="onde" class="flex flex-col gap-4 p-5">
      <h2 class="m-0 text-base font-semibold text-n-slate-12">
        {{ t(`${KEY}.ONDE_TITULO`) }}
      </h2>
      <p v-if="!cuida.length" class="m-0 text-sm leading-6 text-n-slate-12">
        {{ t(`${KEY}.SEM_POST`, { nome: agente.name }) }}
      </p>
      <ul v-else class="flex flex-col gap-3 p-0 m-0 list-none">
        <PostDoAgente
          v-for="item in cuida"
          :key="item.id"
          :cuidado="item"
          @abrir="emit('abrirPost', $event)"
        />
      </ul>
      <AgenteBotao
        v-if="podeEscolher"
        data-escolher-post
        :variante="cuida.length ? 'contorno' : 'primario'"
        tamanho="lg"
        class="w-full sm:w-fit"
        @click="escolher"
      >
        {{ t(`${KEY}.${cuida.length ? 'OUTRO' : 'ESCOLHER'}`) }}
      </AgenteBotao>
    </div>
    <div
      data-linha="sabe"
      class="flex flex-col gap-3 p-5 sm:flex-row sm:items-start sm:justify-between"
    >
      <div class="flex flex-col min-w-0 gap-1">
        <h2 class="m-0 text-base font-semibold text-n-slate-12">
          {{ t(`${KEY}.SABE_TITULO`) }}
        </h2>
        <p class="m-0 text-sm leading-6 line-clamp-3 text-n-slate-12">
          {{ agente.instruction || t(`${KEY}.SABE_VAZIO`) }}
        </p>
        <p
          v-for="fonte in fontes"
          :key="fonte.id"
          data-arquivo
          class="flex flex-wrap items-center gap-2 m-0 mt-1 text-sm font-medium text-n-slate-12"
        >
          <span
            class="i-lucide-paperclip size-4 shrink-0 text-n-slate-11"
            aria-hidden="true"
          />
          {{ nomeDaFonte(fonte) }}
          <span
            v-if="precisaDeVoce(fonte)"
            data-arquivo-ruim
            class="text-n-ruby-11"
          >
            {{ t('AGENTS.AGENTE_DO_POST.SO_COMENTARIOS.MUDAR.ARQUIVO_RUIM') }}
          </span>
        </p>
      </div>
      <AgenteBotao
        v-if="podeGerenciar"
        variante="contorno"
        class="shrink-0"
        data-mudar-sabe
        @click="mudando = true"
      >
        {{ t(`${KEY}.SABE_MUDAR`) }}
      </AgenteBotao>
    </div>
    <div data-linha="privado" class="flex flex-col gap-1 p-5">
      <h2 class="m-0 text-base font-semibold text-n-slate-12">
        {{ t(`${KEY}.PRIVADO_TITULO`) }}
      </h2>
      <p class="m-0 text-sm leading-6 text-n-slate-12">
        {{ t(`${KEY}.PRIVADO`, { nome: agente.name }) }}
      </p>
    </div>
  </section>
  <CriarTipoDeAgente
    v-if="escolhendo"
    :com-posts="comPosts"
    :com-anuncios="comAnuncios"
    @fechar="escolhendo = false"
    @post="cuidarDe"
    @anuncio="cuidarDe"
  />
  <GavetaSabeDosComentarios
    v-if="mudando"
    :agente="agente"
    :fontes="fontes"
    @fechar="mudando = false"
  />
</template>
