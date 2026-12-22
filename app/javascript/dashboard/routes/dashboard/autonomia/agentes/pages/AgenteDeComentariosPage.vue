<script setup>
import { computed, nextTick, onMounted, ref, useId, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import { useRoute, useRouter } from 'vue-router';
import ComentariosIaAPI from 'dashboard/api/comentariosIa';
import AgentesDoPostAPI from 'dashboard/api/agentesDoPost';
import Button from 'dashboard/components-next/button/Button.vue';
import OQueNaoRespondo from 'dashboard/routes/dashboard/campaigns/metaAds/comentariosIa/OQueNaoRespondo.vue';
import { FRASE_DO_DONO_LIMIT } from 'dashboard/routes/dashboard/campaigns/metaAds/comentariosIa/useCuidado';
import AgenteErro from '../components/AgenteErro.vue';
import { ACEITA_ARQUIVO, MAX_INSTRUCAO, erroDoArquivo } from '../utils/pagina';

// Criar o agente que só responde comentários, em duas telas: o que ele precisa saber e como ele responderia. Ele não
// ocupa caixa nenhuma, então não entra no privado. Quem marcou só o comentário cria e já liga aqui; com o privado também
// marcado, volta ao post para montar a mensagem.
const { t } = useI18n();
const route = useRoute();
const router = useRouter();
const KEY = 'AGENTS.AGENTE_DO_POST.SO_COMENTARIOS';
const MAX_NOME = 40;
const base = `comentarios-${useId()}`;

const passo = ref('saber');
const texto = ref('');
const arquivo = ref(null);
const arquivoErrado = ref('');
// O assunto que a pessoa quer responder pessoalmente: vai no cuidado do post, não no que o agente sabe. Nulo até a
// primeira resposta, que traz o que ela já tinha escrito no post.
const assunto = ref(null);
const nome = ref(t(`${KEY}.VER.NOME_PADRAO`));
const post = ref(null);
const ensaio = ref(null);
const escrevendo = ref(false);
const criando = ref(false);
// O que falhou, para o aviso e o "Tentar de novo": 'saber' (escrever as respostas) ou 'ver' (criar).
const falhou = ref('');
const semChave = ref(false);
const faltaContar = ref('');
// Os exemplos do post que ainda não tem comentário.
const PERGUNTAS = ['ONDE', 'PRAZO'];
const titulo = ref(null);
const campoTexto = ref(null);
const campoArquivo = ref(null);

// O anúncio vem sem perfil.
const doAnuncio = computed(() => !route.query.perfil);
const postId = computed(() => route.query.comentarios);
const perfil = computed(() => route.query.perfil);
const alvo = computed(() =>
  doAnuncio.value
    ? { kind: 'ad', id: postId.value }
    : { kind: 'post', id: postId.value, perfil: perfil.value }
);
const rede = computed(() =>
  perfil.value?.startsWith('facebook') ? 'facebook' : 'instagram'
);
const deOnde = computed(() => {
  if (doAnuncio.value) return 'FROM_AD';
  return rede.value === 'facebook' ? 'FROM_PAGE' : 'FROM_POST';
});
// `volta`: o endereço da tela do post ou do anúncio que chamou, com o que a pessoa já tinha marcado nela. Só vale um
// endereço do painel; sem ele, a tela do alvo.
const volta = computed(() =>
  router.resolve(
    route.query.volta?.startsWith('/app/')
      ? route.query.volta
      : {
          name: doAnuncio.value
            ? 'campaigns_meta_ads_cuidar'
            : 'seus_posts_cuidar',
          params: doAnuncio.value
            ? { adId: postId.value }
            : { postId: postId.value },
          query: perfil.value ? { perfil: perfil.value } : {},
        }
  )
);
const soComentario = computed(() => volta.value.query.modos === 'comment');
const CUIDADO = 'META_ADS_COMMENTS_AI.SCREEN';
const numero = computed(() => (passo.value === 'saber' ? 1 : 2));
// Quem comentou, como a rede mostra; a pergunta de exemplo não tem autor.
const autor = ({ author, network }) => {
  if (!author) return t(`${KEY}.VER.ALGUEM`);
  return network === 'instagram' ? `@${author}` : author;
};
const rotuloDaAcao = computed(() => {
  if (passo.value === 'ver' && !escrevendo.value) {
    if (criando.value) return t(`${KEY}.VER.CRIANDO`);
    return t(`${KEY}.VER.${soComentario.value ? 'CRIAR_E_LIGAR' : 'CRIAR'}`);
  }
  if (!escrevendo.value) return t(`${KEY}.SABER.SEGUIR`);
  // Ao refazer por causa do assunto, o arquivo já foi lido.
  const lendoArquivo = arquivo.value && passo.value === 'saber';
  return t(`${KEY}.SABER.${lendoArquivo ? 'LENDO_ARQUIVO' : 'LENDO'}`);
});
const textoDoPasso = computed(() => {
  if (passo.value === 'ver' && !ensaio.value.do_post) return 'TEXTO_INVENTADO';
  return doAnuncio.value ? 'TEXTO_ANUNCIO' : 'TEXTO';
});

onMounted(async () => {
  titulo.value?.focus();
  try {
    if (doAnuncio.value) {
      const { data } = await AgentesDoPostAPI.anuncios();
      const anuncio = data.anuncios.find(item => item.id === postId.value);
      post.value = { text: anuncio?.name, image_url: anuncio?.image_url };
      return;
    }
    const { data } = await ComentariosIaAPI.getPostDoCuidado(alvo.value);
    post.value = data.post;
  } catch {
    // Sem a foto e a legenda, a criação segue: elas só dizem de que post é.
  }
});
watch(passo, async () => {
  await nextTick();
  titulo.value?.focus();
});

const enderecoDoPost = (query = {}) => ({
  path: volta.value.path,
  query: { ...volta.value.query, ...query },
});
// "Voltar" desfaz a última tela, venha ela de Agentes ou do post; sem histórico, vai ao post.
const voltar = () => {
  if (router.options.history.state.back) router.back();
  else router.push(enderecoDoPost());
};
const passoAnterior = () => {
  falhou.value = '';
  passo.value = 'saber';
};

const escolherArquivo = evento => {
  const [escolhido] = evento.target.files;
  evento.target.value = '';
  if (!escolhido) return;
  arquivoErrado.value = erroDoArquivo(escolhido);
  if (!arquivoErrado.value) arquivo.value = escolhido;
};

// O que vai no ensaio e na criação é o mesmo, para a resposta que a pessoa viu ser a que vai sair.
const dados = () => ({
  nome: nome.value.trim(),
  texto: texto.value,
  arquivo: arquivo.value,
  assuntoProibido: assunto.value?.trim(),
});
const verComoResponde = async () => {
  if (escrevendo.value) return;
  escrevendo.value = true;
  falhou.value = '';
  semChave.value = false;
  try {
    const { data } = await ComentariosIaAPI.ensaiarAgente(alvo.value, {
      ...dados(),
      perguntas: PERGUNTAS.map(chave => t(`${KEY}.VER.PERGUNTAS.${chave}`)),
    });
    if (data.status !== 'ready') {
      semChave.value = data.status === 'sem_chave';
      falhou.value = 'saber';
      return;
    }
    ensaio.value = data;
    assunto.value ??= data.assunto_proibido;
    faltaContar.value = '';
    passo.value = 'ver';
  } catch {
    falhou.value = 'saber';
  } finally {
    escrevendo.value = false;
  }
};
const contarParaEle = async pergunta => {
  faltaContar.value = pergunta;
  passo.value = 'saber';
  await nextTick();
  campoTexto.value?.focus();
};

const podeCriar = computed(
  () =>
    !escrevendo.value &&
    !!nome.value.trim() &&
    (assunto.value || '').trim().length <= FRASE_DO_DONO_LIMIT
);
const criar = async () => {
  if (criando.value || !podeCriar.value) return;
  criando.value = true;
  falhou.value = '';
  try {
    // Cria e liga de uma vez: se ligar falhar, o agente não fica criado.
    const { data } = await ComentariosIaAPI.criarAgente(alvo.value, {
      ...dados(),
      ligar: soComentario.value,
    });
    await router.replace(
      enderecoDoPost({
        agente: data.agente.id,
        ...(data.ligou ? { ligou: 1 } : { novo: 1 }),
      })
    );
  } catch {
    falhou.value = 'ver';
  } finally {
    criando.value = false;
  }
};
</script>

<template>
  <section
    class="flex flex-col w-full h-full min-w-0 overflow-y-auto bg-n-slate-2"
  >
    <div
      data-agente-de-comentarios
      :data-passo="passo"
      class="flex flex-col w-full max-w-3xl gap-5 p-4 pb-24 mx-auto sm:p-5 lg:p-8"
    >
      <button
        type="button"
        data-voltar
        :disabled="criando"
        class="inline-flex items-center self-start gap-2 px-4 text-sm font-medium transition border-0 min-h-11 rounded-xl bg-n-solid-1 text-n-slate-12 ring-1 ring-inset ring-n-weak hover:bg-n-alpha-1 focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-n-brand"
        @click="voltar"
      >
        <span
          class="i-lucide-arrow-left size-4 rtl:rotate-180"
          aria-hidden="true"
        />
        {{ t(`${KEY}.VOLTAR`) }}
      </button>

      <header data-post class="flex items-center gap-4">
        <img
          v-if="post?.image_url"
          :src="post.image_url"
          alt=""
          class="object-cover size-16 shrink-0 rounded-xl"
        />
        <span v-else class="size-16 shrink-0 rounded-xl bg-n-alpha-1" />
        <div class="flex flex-col min-w-0 gap-1">
          <h2 class="m-0 text-xl font-semibold text-n-slate-12">
            {{ t(`${CUIDADO}.TITLE`) }}
          </h2>
          <p class="m-0 text-sm text-n-slate-11">
            {{ t(`${CUIDADO}.${deOnde}`) }}
          </p>
          <p v-if="post?.text" class="m-0 text-sm line-clamp-2 text-n-slate-12">
            {{ post.text }}
          </p>
        </div>
      </header>

      <form
        :aria-labelledby="`${base}-titulo`"
        novalidate
        class="flex flex-col gap-5 p-5 rounded-2xl bg-n-solid-1 ring-1 ring-inset ring-n-weak sm:p-6"
        @submit.prevent="passo === 'saber' ? verComoResponde() : criar()"
      >
        <div class="flex flex-col gap-2">
          <div class="flex gap-1.5" aria-hidden="true">
            <span
              v-for="barra in 2"
              :key="barra"
              class="h-1.5 flex-1 rounded-full"
              :class="barra <= numero ? 'bg-n-brand' : 'bg-n-alpha-2'"
            />
          </div>
          <p class="m-0 text-sm font-medium text-n-slate-11">
            {{ t(`${KEY}.PASSO`, { n: numero }) }}
          </p>
        </div>
        <div class="flex flex-col gap-1">
          <h3
            :id="`${base}-titulo`"
            ref="titulo"
            tabindex="-1"
            class="m-0 text-lg font-semibold text-n-slate-12 focus:outline-none"
          >
            {{ t(`${KEY}.${passo.toUpperCase()}.TITULO`) }}
          </h3>
          <p class="m-0 text-base leading-6 text-n-slate-11">
            {{ t(`${KEY}.${passo.toUpperCase()}.${textoDoPasso}`) }}
          </p>
        </div>

        <template v-if="passo === 'saber'">
          <p
            v-if="faltaContar"
            data-falta
            class="px-4 py-3 m-0 text-base leading-6 rounded-xl bg-n-amber-2 ring-1 ring-inset ring-n-amber-6 text-n-slate-12"
          >
            {{ t(`${KEY}.SABER.FALTA`, { pergunta: faltaContar }) }}
          </p>
          <textarea
            ref="campoTexto"
            v-model="texto"
            data-saber
            rows="6"
            :aria-labelledby="`${base}-titulo`"
            :placeholder="t(`${KEY}.SABER.EXEMPLO`)"
            :readonly="escrevendo"
            :maxlength="MAX_INSTRUCAO"
            class="!mb-0 w-full min-h-40 resize-y rounded-xl border-0 bg-n-solid-1 px-3 py-2 text-base leading-6 text-n-slate-12 ring-1 ring-inset ring-n-weak focus:outline-none focus:ring-2 focus:ring-n-brand"
          />
          <div class="flex flex-wrap items-center gap-x-4 gap-y-2">
            <input
              ref="campoArquivo"
              data-arquivo-campo
              type="file"
              :accept="ACEITA_ARQUIVO"
              class="hidden"
              @change="escolherArquivo"
            />
            <span
              v-if="arquivo"
              data-arquivo
              class="inline-flex items-center max-w-full gap-2 text-sm font-medium rounded-xl ps-4 bg-n-alpha-2 text-n-slate-12"
            >
              <span
                class="i-lucide-paperclip size-4 shrink-0"
                aria-hidden="true"
              />
              <span class="truncate">{{ arquivo.name }}</span>
              <button
                type="button"
                :aria-label="t(`${KEY}.SABER.TIRAR`, { nome: arquivo.name })"
                class="grid border-0 bg-transparent rounded-xl size-11 place-items-center shrink-0 text-n-slate-11 hover:bg-n-alpha-2"
                @click="arquivo = null"
              >
                <span class="i-lucide-x size-4" aria-hidden="true" />
              </button>
            </span>
            <template v-else>
              <Button
                type="button"
                data-anexar
                slate
                faded
                icon="i-lucide-paperclip"
                class="!min-h-11 !rounded-xl"
                :label="t(`${KEY}.SABER.ARQUIVO`)"
                @click="campoArquivo.click()"
              />
              <span class="text-sm text-n-slate-11">
                {{ t(`${KEY}.SABER.ARQUIVO_DICA`) }}
              </span>
            </template>
          </div>
          <p
            v-if="arquivoErrado"
            data-arquivo-errado
            role="alert"
            class="m-0 text-sm font-medium text-n-ruby-11"
          >
            {{ t(arquivoErrado) }}
          </p>
          <p
            data-nao-sabe
            class="flex items-start gap-2 m-0 text-sm leading-6 text-n-slate-12"
          >
            <span
              class="mt-1 i-lucide-info size-4 shrink-0 text-n-slate-11"
              aria-hidden="true"
            />
            {{ t(`${KEY}.SABER.NAO_SABE`) }}
          </p>
        </template>

        <template v-else>
          <p
            v-if="!ensaio.arquivo_lido"
            data-arquivo-depois
            class="px-4 py-3 m-0 text-sm leading-6 rounded-xl bg-n-amber-2 ring-1 ring-inset ring-n-amber-6 text-n-slate-12"
          >
            {{ t(`${KEY}.VER.ARQUIVO_DEPOIS`) }}
          </p>
          <div
            v-for="(exemplo, indice) in ensaio.exemplos"
            :key="indice"
            data-exemplo
            class="flex flex-col gap-3 p-4 rounded-xl ring-1 ring-inset ring-n-weak"
          >
            <p class="m-0 text-base leading-6 text-n-slate-12">
              <span class="block text-sm font-semibold text-n-slate-11">
                {{ autor(exemplo) }}
              </span>
              {{ exemplo.text }}
            </p>
            <template v-if="exemplo.answer">
              <span
                class="inline-flex w-fit items-center gap-1.5 rounded-full bg-n-teal-3 px-3 py-1 text-sm font-semibold text-n-teal-11"
              >
                <span
                  class="i-lucide-message-circle-reply size-4"
                  aria-hidden="true"
                />
                {{ t(`${KEY}.VER.SELO`) }}
              </span>
              <p
                data-resposta
                class="px-4 py-2 m-0 text-sm leading-6 rounded-tl-md w-fit rounded-2xl bg-n-alpha-2 text-n-slate-12"
              >
                {{ exemplo.answer }}
              </p>
            </template>
            <template v-else>
              <span
                data-fica
                class="inline-flex w-fit items-center gap-1.5 rounded-full bg-n-amber-3 px-3 py-1 text-sm font-semibold text-n-amber-11"
              >
                <span class="i-lucide-hand size-4" aria-hidden="true" />
                {{ t(`${KEY}.VER.SELO_FICA`) }}
              </span>
              <p class="m-0 text-sm leading-6 text-n-slate-12">
                {{
                  t(`${KEY}.VER.${exemplo.material ? 'FICA_MATERIAL' : 'FICA'}`)
                }}
              </p>
              <!-- #4039: quem pediu o que o post promete não espera uma resposta que falta ao agente. -->
              <Button
                v-if="!exemplo.material"
                type="button"
                data-contar
                slate
                faded
                icon="i-lucide-pencil"
                class="!min-h-11 w-fit !rounded-xl"
                :label="t(`${KEY}.VER.CONTAR`)"
                @click="contarParaEle(exemplo.text)"
              />
            </template>
          </div>
          <OQueNaoRespondo
            v-if="soComentario"
            v-model="assunto"
            no-comentario
            escreve
            @change="verComoResponde"
          />
          <div class="flex flex-col gap-1">
            <label
              :for="`${base}-nome`"
              class="text-base font-semibold text-n-slate-12"
            >
              {{ t(`${KEY}.VER.NOME`) }}
            </label>
            <p
              :id="`${base}-dica`"
              class="m-0 text-sm leading-6 text-n-slate-11"
            >
              {{ t(`${KEY}.VER.NOME_DICA`) }}
            </p>
            <input
              :id="`${base}-nome`"
              v-model="nome"
              data-nome
              :maxlength="MAX_NOME"
              autocomplete="off"
              :readonly="criando"
              :aria-describedby="`${base}-dica`"
              class="!mb-0 mt-1 min-h-11 w-full rounded-xl border-0 bg-n-solid-1 px-3 text-base text-n-slate-12 ring-1 ring-inset ring-n-weak focus:outline-none focus:ring-2 focus:ring-n-brand"
            />
          </div>
        </template>
        <AgenteErro
          v-if="falhou"
          data-erro
          :titulo="t(`${KEY}.${falhou.toUpperCase()}.ERRO`)"
          :garantia="
            t(
              semChave
                ? 'AGENTS.AGENTE_DO_POST.MOTIVO_DA_PORTA.sem_chave'
                : `${KEY}.${falhou.toUpperCase()}.ERRO_GARANTIA`
            )
          "
          :acao="t('AGENTS.JORNADA.COMUM.TENTAR_DE_NOVO')"
          @acao="falhou === 'saber' ? verComoResponde() : criar()"
        />

        <div
          v-if="!falhou"
          class="sticky bottom-0 z-10 flex flex-row flex-wrap items-center gap-2 px-5 pt-3 -mx-5 -mb-5 border border-solid rounded-b-2xl border-n-weak bg-n-solid-1 pb-[4.5rem] sm:-mx-6 sm:-mb-6 sm:gap-x-4 sm:px-6 sm:pb-4"
        >
          <p
            v-if="passo === 'ver'"
            data-ainda-nao
            class="w-full m-0 mb-1 text-sm leading-6 order-first text-n-slate-12"
          >
            {{ t(`${KEY}.VER.${soComentario ? 'AO_LIGAR' : 'AINDA_NAO'}`) }}
          </p>
          <Button
            type="submit"
            :data-ver="passo === 'saber' ? '' : undefined"
            :data-criar="passo === 'ver' ? '' : undefined"
            :icon="
              passo === 'ver' && soComentario
                ? 'i-lucide-sparkles'
                : 'i-lucide-arrow-right'
            "
            :label="rotuloDaAcao"
            :is-loading="escrevendo || criando"
            :disabled="passo === 'ver' && !podeCriar"
            class="!min-h-12 flex-1 !rounded-xl sm:flex-none"
          />
          <button
            v-if="passo === 'ver'"
            type="button"
            data-passo-anterior
            class="px-2 text-sm font-medium bg-transparent border-0 rounded-lg order-first min-h-11 w-fit text-start text-n-blue-11 hover:underline focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-n-brand sm:order-none"
            @click="passoAnterior"
          >
            {{ t(`${KEY}.PASSO_ANTERIOR`) }}
          </button>
        </div>
      </form>
    </div>
  </section>
</template>
