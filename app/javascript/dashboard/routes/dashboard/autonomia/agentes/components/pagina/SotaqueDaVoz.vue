<script setup>
import { computed, nextTick, onBeforeUnmount, ref, useId, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import EscolhaRadio from '../EscolhaRadio.vue';

// #3662 — o sotaque da agente na ligação (só no GPT-Live: a gaveta só mostra com a lista `sotaques` do servidor).
// Três modos: o padrão (jeito da capital paulista), um sotaque escolhido para todas as ligações (Beta) e o sotaque da
// região de quem liga, pelo DDD (Beta). Cada sotaque tem uma amostra para ouvir: a mesma voz, recortada do teste de
// ouvido aprovado (rodada 7), em /audio/dashboard/sotaques/<chave>.mp3.
// - Voz masculina: o sotaque não pega nela, e ela fica sempre no padrão. As duas opções Beta aparecem desligadas, com o
//   motivo, e a escolha gravada fica guardada para quando a voz for a feminina. Sem amostra: todas são da voz feminina.
// - Pelo DDD: "Ver o sotaque de cada região" abre o mapa em palavras (o de Voz::SotaquePorDdd), com a amostra de cada um.
// - "Escolher o sotaque" sem um sotaque marcado: o Salvar da gaveta pergunta qual (`mostrarFalta`), e o foco vai para a
//   lista. A amostra que não toca não impede nada: a frase aparece na linha dela, diz o que conferir e que a escolha vale
//   do mesmo jeito.
const props = defineProps({
  nome: { type: String, required: true },
  sotaques: { type: Array, required: true },
  masculina: { type: Boolean, default: false },
  falta: { type: Boolean, default: false },
});

const modo = defineModel('modo', { type: String, default: 'padrao' });
const escolhido = defineModel('escolhido', { type: String, default: null });

const { t } = useI18n();
const NS = 'AGENTS.JORNADA.PAGINA.LIGACOES.GAVETA.SOTAQUE';
const base = `sotaque-${useId()}`;
const PADRAO = 'sao_paulo';

const amostra = chave => `/audio/dashboard/sotaques/${chave}.mp3`;
const nomeDoSotaque = chave => t(`${NS}.LISTA.${chave.toUpperCase()}.NOME`);
const cidadeDoSotaque = chave => t(`${NS}.LISTA.${chave.toUpperCase()}.CIDADE`);
// O mapa do DDD em palavras: a região e o sotaque que ela ouve (o padrão fecha a lista, com as regiões sem sotaque).
const regiao = chave =>
  chave === PADRAO
    ? t(`${NS}.REGIOES_DO_PADRAO`)
    : t(`${NS}.LISTA.${chave.toUpperCase()}.REGIAO`);
const sotaqueDaRegiao = chave =>
  chave === PADRAO ? t(`${NS}.PADRAO_TITULO`) : nomeDoSotaque(chave);

const opcoes = computed(() => [
  {
    valor: 'padrao',
    titulo: t(`${NS}.PADRAO_TITULO`),
    texto: t(`${NS}.PADRAO_TEXTO`, { nome: props.nome }),
  },
  {
    valor: 'escolher',
    titulo: t(`${NS}.ESCOLHER_TITULO`),
    texto: t(`${NS}.${props.masculina ? 'SO_FEMININA' : 'ESCOLHER_TEXTO'}`, {
      nome: props.nome,
    }),
    etiqueta: t(`${NS}.BETA`),
    desabilitada: props.masculina,
  },
  {
    valor: 'ddd',
    titulo: t(`${NS}.DDD_TITULO`),
    texto: t(`${NS}.${props.masculina ? 'SO_FEMININA' : 'DDD_TEXTO'}`, {
      nome: props.nome,
    }),
    etiqueta: t(`${NS}.BETA`),
    desabilitada: props.masculina,
  },
]);

// Na voz masculina vale o padrão, seja qual for o modo gravado.
const modoNaTela = computed({
  get: () => (props.masculina ? 'padrao' : modo.value),
  set: valor => {
    modo.value = valor;
  },
});

// Uma amostra tocando por vez. `tocando` é a chave; `semSom` a que não tocou.
const tocando = ref(null);
const semSom = ref(null);
let audio = null;

const parar = () => {
  audio?.pause();
  audio = null;
  tocando.value = null;
};

const ouvir = async chave => {
  if (tocando.value === chave) {
    parar();
    return;
  }
  parar();
  semSom.value = null;
  const este = new Audio(amostra(chave));
  este.onended = () => audio === este && parar();
  audio = este;
  tocando.value = chave;
  try {
    await este.play();
  } catch (erro) {
    // Pausada por outra amostra antes de começar (AbortError): não é falta de som.
    if (audio !== este || erro?.name === 'AbortError') return;
    parar();
    semSom.value = chave;
  }
};

onBeforeUnmount(parar);
// Trocar de modo some com o botão da amostra: a amostra para junto.
watch(modoNaTela, () => {
  parar();
  semSom.value = null;
});

const verRegioes = ref(false);
// Recolher a lista some com o botão da amostra: a amostra para junto.
const alternarRegioes = () => {
  if (verRegioes.value) {
    parar();
    semSom.value = null;
  }
  verRegioes.value = !verRegioes.value;
};

// A lista do "Escolher o sotaque": grupo de rádio (setas andam e marcam), com o "Ouvir" de cada sotaque ao lado.
const radios = ref([]);
const comFoco = chave =>
  (escolhido.value && props.sotaques.includes(escolhido.value)
    ? escolhido.value
    : props.sotaques[0]) === chave;

const mover = async (evento, chave, passo) => {
  evento.preventDefault();
  const lista = props.sotaques;
  const proxima =
    lista[(lista.indexOf(chave) + passo + lista.length) % lista.length];
  escolhido.value = proxima;
  await nextTick();
  radios.value[lista.indexOf(proxima)]?.focus();
};

const aoTeclar = (evento, chave) => {
  if (evento.key === 'ArrowDown' || evento.key === 'ArrowRight')
    mover(evento, chave, 1);
  else if (evento.key === 'ArrowUp' || evento.key === 'ArrowLeft')
    mover(evento, chave, -1);
  else if (evento.key === ' ') {
    evento.preventDefault();
    escolhido.value = chave;
  }
};

// O Salvar da gaveta chama quando falta o sotaque: leva o foco à lista.
const focarLista = () => radios.value[0]?.focus();
defineExpose({ focarLista });

const OUVIR =
  'grid shrink-0 rounded-xl place-items-center size-11 text-n-slate-12 hover:bg-n-alpha-2 focus-visible:outline focus-visible:outline-2 focus-visible:outline-n-blue-11';
const LISTA =
  'flex flex-col overflow-hidden rounded-xl bg-n-solid-1 ring-1 ring-inset ring-n-slate-7 divide-y divide-n-weak';
</script>

<template>
  <section
    data-sotaque
    class="flex flex-col gap-2"
    :aria-labelledby="`${base}-titulo`"
  >
    <h4
      :id="`${base}-titulo`"
      class="m-0 text-base font-semibold text-n-slate-12"
    >
      {{ t(`${NS}.TITULO`, { nome }) }}
    </h4>
    <p class="m-0 text-sm text-n-slate-11">
      {{ t(`${NS}.TEXTO`, { nome }) }}
    </p>

    <EscolhaRadio
      v-model="modoNaTela"
      :rotulo="t(`${NS}.TITULO`, { nome })"
      :opcoes="opcoes"
    >
      <template #depois-padrao>
        <div
          v-if="modoNaTela === 'padrao' && !masculina"
          class="flex flex-col gap-1 ps-4"
        >
          <div class="flex items-center gap-2">
            <button
              type="button"
              data-ouvir="sao_paulo"
              :class="OUVIR"
              class="ring-1 ring-inset ring-n-slate-7 bg-n-solid-1"
              :aria-label="
                t(`${NS}.${tocando === PADRAO ? 'PARAR' : 'OUVIR_PADRAO'}`)
              "
              @click="ouvir(PADRAO)"
            >
              <span
                :class="
                  tocando === PADRAO ? 'i-lucide-square' : 'i-lucide-play'
                "
                class="size-4"
                aria-hidden="true"
              />
            </button>
            <span class="text-sm text-n-slate-11" aria-hidden="true">
              {{ t(`${NS}.${tocando === PADRAO ? 'PARAR' : 'OUVIR_PADRAO'}`) }}
            </span>
          </div>
          <p
            v-if="semSom === PADRAO"
            data-sem-som
            role="status"
            class="m-0 text-sm text-n-slate-11"
          >
            {{ t(`${NS}.SEM_SOM`) }}
          </p>
        </div>
      </template>

      <template #depois-escolher>
        <div
          v-if="modoNaTela === 'escolher'"
          data-lista-sotaques
          class="flex flex-col gap-2 ps-4"
        >
          <p
            v-if="falta && !escolhido"
            data-falta-sotaque
            role="alert"
            class="flex items-start gap-2 m-0 text-sm font-medium text-n-ruby-11"
          >
            <span
              class="i-lucide-circle-alert size-4 mt-0.5 shrink-0"
              aria-hidden="true"
            />
            {{ t(`${NS}.FALTA`) }}
          </p>
          <p :id="`${base}-dica`" class="m-0 text-sm text-n-slate-11">
            {{ t(`${NS}.LISTA_DICA`) }}
          </p>
          <div
            role="radiogroup"
            :aria-label="t(`${NS}.LISTA_ROTULO`)"
            :aria-describedby="`${base}-dica`"
            :class="LISTA"
          >
            <div
              v-for="chave in sotaques"
              :key="chave"
              class="flex flex-col"
              :class="escolhido === chave ? 'bg-n-blue-2' : ''"
            >
              <div class="flex items-center gap-1 pe-1">
                <button
                  ref="radios"
                  type="button"
                  role="radio"
                  :data-sotaque-opcao="chave"
                  :aria-checked="escolhido === chave ? 'true' : 'false'"
                  :tabindex="comFoco(chave) ? '0' : '-1'"
                  class="flex items-center flex-1 min-w-0 gap-3 px-3 py-2 text-start min-h-11 hover:bg-n-alpha-2 focus-visible:outline focus-visible:outline-2 focus-visible:-outline-offset-2 focus-visible:outline-n-blue-11"
                  @click="escolhido = chave"
                  @keydown="aoTeclar($event, chave)"
                >
                  <span
                    aria-hidden="true"
                    class="grid rounded-full place-items-center size-5 shrink-0 ring-2 ring-inset"
                    :class="
                      escolhido === chave ? 'ring-n-blue-11' : 'ring-n-slate-8'
                    "
                  >
                    <span
                      v-if="escolhido === chave"
                      class="rounded-full size-2.5 bg-n-blue-11"
                    />
                  </span>
                  <span class="flex flex-wrap items-baseline min-w-0 gap-x-2">
                    <span class="text-sm font-medium text-n-slate-12">
                      {{ nomeDoSotaque(chave) }}
                    </span>
                    <span class="text-sm text-n-slate-11">
                      {{ cidadeDoSotaque(chave) }}
                    </span>
                  </span>
                </button>
                <button
                  type="button"
                  :data-ouvir="chave"
                  :class="OUVIR"
                  :tabindex="comFoco(chave) ? '0' : '-1'"
                  :aria-label="
                    t(`${NS}.${tocando === chave ? 'PARAR' : 'OUVIR'}`, {
                      sotaque: nomeDoSotaque(chave),
                    })
                  "
                  @click="ouvir(chave)"
                >
                  <span
                    :class="
                      tocando === chave ? 'i-lucide-square' : 'i-lucide-play'
                    "
                    class="size-4"
                    aria-hidden="true"
                  />
                </button>
              </div>
              <p
                v-if="semSom === chave"
                data-sem-som
                role="status"
                class="px-3 pb-2 m-0 text-sm text-n-slate-11"
              >
                {{ t(`${NS}.SEM_SOM`) }}
              </p>
            </div>
          </div>
          <p
            data-aviso-beta
            class="flex items-start gap-2 m-0 text-sm text-n-slate-11"
          >
            <span
              class="i-lucide-flask-conical size-4 mt-0.5 shrink-0"
              aria-hidden="true"
            />
            {{ t(`${NS}.AVISO_BETA`, { nome }) }}
          </p>
        </div>
      </template>

      <template #depois-ddd>
        <div
          v-if="modoNaTela === 'ddd'"
          data-regioes
          class="flex flex-col gap-2 ps-4"
        >
          <button
            type="button"
            data-ver-regioes
            :aria-expanded="verRegioes ? 'true' : 'false'"
            :aria-controls="`${base}-regioes`"
            class="inline-flex items-center gap-1 text-sm font-semibold rounded-lg min-h-11 w-fit text-n-blue-11 hover:underline focus-visible:outline focus-visible:outline-2 focus-visible:outline-n-blue-11"
            @click="alternarRegioes"
          >
            {{ t(`${NS}.VER_REGIOES`) }}
            <span
              :class="
                verRegioes ? 'i-lucide-chevron-up' : 'i-lucide-chevron-down'
              "
              class="size-4"
              aria-hidden="true"
            />
          </button>
          <ul
            v-if="verRegioes"
            :id="`${base}-regioes`"
            :class="LISTA"
            class="p-0 m-0 list-none"
          >
            <li
              v-for="chave in [...sotaques, PADRAO]"
              :key="chave"
              class="flex flex-col"
            >
              <div class="flex items-center gap-2 py-1 ps-3 pe-1">
                <p class="flex flex-col flex-1 min-w-0 m-0 text-sm">
                  <span class="font-medium text-n-slate-12">
                    {{ sotaqueDaRegiao(chave) }}
                  </span>
                  <span class="text-n-slate-11">{{ regiao(chave) }}</span>
                </p>
                <button
                  type="button"
                  :data-ouvir-regiao="chave"
                  :class="OUVIR"
                  :aria-label="
                    t(`${NS}.${tocando === chave ? 'PARAR' : 'OUVIR'}`, {
                      sotaque: sotaqueDaRegiao(chave),
                    })
                  "
                  @click="ouvir(chave)"
                >
                  <span
                    :class="
                      tocando === chave ? 'i-lucide-square' : 'i-lucide-play'
                    "
                    class="size-4"
                    aria-hidden="true"
                  />
                </button>
              </div>
              <p
                v-if="semSom === chave"
                data-sem-som
                role="status"
                class="px-3 pb-2 m-0 text-sm text-n-slate-11"
              >
                {{ t(`${NS}.SEM_SOM`) }}
              </p>
            </li>
          </ul>
          <p
            data-aviso-beta
            class="flex items-start gap-2 m-0 text-sm text-n-slate-11"
          >
            <span
              class="i-lucide-flask-conical size-4 mt-0.5 shrink-0"
              aria-hidden="true"
            />
            {{ t(`${NS}.AVISO_BETA`, { nome }) }}
          </p>
        </div>
      </template>
    </EscolhaRadio>
  </section>
</template>
