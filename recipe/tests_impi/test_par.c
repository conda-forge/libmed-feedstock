/* Parallel MED through the C API, on 2 ranks.
 *
 * Both ranks write their own block of the node coordinates and of a nodal field
 * into one file opened with MEDparFileOpen. The file is then read back twice:
 *   - in parallel, where each rank reads the block written by the other rank
 *   - sequentially, where rank 0 reads everything with MEDfileOpen
 * and every value is compared with the one that was written.
 */
#include <stdio.h>
#include <stdlib.h>

#include <mpi.h>
#include <med.h>

#define NNODES 1001 /* odd, so that the two blocks differ in size */
#define SDIM 3
#define NCOMP 2

static const char fname[] = "test_par_c.med";
static const char mesh[] = "mesh";
static const char field[] = "field";
static int rank = -1;

#define CHECK(cond, what)                                                      \
  do {                                                                         \
    if (!(cond)) {                                                             \
      fprintf(stderr, "rank %d: FAILED: %s (line %d)\n", rank, what, __LINE__);\
      fflush(stderr);                                                          \
      MPI_Abort(MPI_COMM_WORLD, 1);                                            \
      exit(1);                                                                 \
    }                                                                          \
  } while (0)

static double coo_value(int node, int dim) { return 10.0 * node + dim + 0.25; }
static double field_value(int node, int comp) { return -3.0 * node + 0.5 * comp; }

/* First node (0-based) and number of nodes in the block of a rank */
static void block(int owner, int *first, int *count)
{
  *first = owner == 0 ? 0 : NNODES / 2;
  *count = owner == 0 ? NNODES / 2 : NNODES - NNODES / 2;
}

static void make_filter(med_idt fid, int owner, int ncomp, med_filter *filter)
{
  int first, count;
  block(owner, &first, &count);
  CHECK(MEDfilterBlockOfEntityCr(fid, NNODES, 1, ncomp, MED_ALL_CONSTITUENT,
                                 MED_FULL_INTERLACE, MED_COMPACT_STMODE,
                                 MED_NO_PROFILE, first + 1, count, 1, count, 0,
                                 filter) >= 0, "MEDfilterBlockOfEntityCr");
}

static void check_values(const double *coo, const double *val, int first, int count)
{
  int i, j;
  for (i = 0; i < count; ++i) {
    for (j = 0; j < SDIM; ++j)
      CHECK(coo[i * SDIM + j] == coo_value(first + i, j), "coordinate value");
    for (j = 0; j < NCOMP; ++j)
      CHECK(val[i * NCOMP + j] == field_value(first + i, j), "field value");
  }
}

int main(int argc, char **argv)
{
  med_idt fid;
  med_filter coo_filter = MED_FILTER_INIT, val_filter = MED_FILTER_INIT;
  double *coo, *val;
  int size, first, count, i, j;

  CHECK(MPI_Init(&argc, &argv) == MPI_SUCCESS, "MPI_Init");
  MPI_Comm_rank(MPI_COMM_WORLD, &rank);
  MPI_Comm_size(MPI_COMM_WORLD, &size);
  CHECK(size == 2, "the test needs exactly 2 ranks");

  coo = malloc(NNODES * SDIM * sizeof(double));
  val = malloc(NNODES * NCOMP * sizeof(double));
  CHECK(coo && val, "malloc");

  /* Write: one file, one block per rank */
  fid = MEDparFileOpen(fname, MED_ACC_CREAT, MPI_COMM_WORLD, MPI_INFO_NULL);
  CHECK(fid >= 0, "MEDparFileOpen (create)");
  CHECK(MEDmeshCr(fid, mesh, SDIM, SDIM, MED_UNSTRUCTURED_MESH, "parallel test", "s",
                  MED_SORT_DTIT, MED_CARTESIAN,
                  "x               y               z               ",
                  "m               m               m               ") >= 0, "MEDmeshCr");
  CHECK(MEDfieldCr(fid, field, MED_FLOAT64, NCOMP,
                   "a               b               ",
                   "m               m               ", "s", mesh) >= 0, "MEDfieldCr");

  block(rank, &first, &count);
  for (i = 0; i < count; ++i) {
    for (j = 0; j < SDIM; ++j) coo[i * SDIM + j] = coo_value(first + i, j);
    for (j = 0; j < NCOMP; ++j) val[i * NCOMP + j] = field_value(first + i, j);
  }
  make_filter(fid, rank, SDIM, &coo_filter);
  make_filter(fid, rank, NCOMP, &val_filter);
  CHECK(MEDmeshNodeCoordinateAdvancedWr(fid, mesh, MED_NO_DT, MED_NO_IT, 0.0,
                                        &coo_filter, coo) >= 0, "coordinates write");
  CHECK(MEDfieldValueAdvancedWr(fid, field, MED_NO_DT, MED_NO_IT, 0.0, MED_NODE, MED_NONE,
                                MED_NO_LOCALIZATION, &val_filter,
                                (unsigned char *)val) >= 0, "field write");
  CHECK(MEDfilterClose(&coo_filter) >= 0, "MEDfilterClose");
  CHECK(MEDfilterClose(&val_filter) >= 0, "MEDfilterClose");
  CHECK(MEDfileClose(fid) >= 0, "MEDfileClose");
  MPI_Barrier(MPI_COMM_WORLD);

  /* Read in parallel the block written by the other rank */
  for (i = 0; i < NNODES * SDIM; ++i) coo[i] = -1.0;
  for (i = 0; i < NNODES * NCOMP; ++i) val[i] = 1.0;
  fid = MEDparFileOpen(fname, MED_ACC_RDONLY, MPI_COMM_WORLD, MPI_INFO_NULL);
  CHECK(fid >= 0, "MEDparFileOpen (read)");
  block(1 - rank, &first, &count);
  make_filter(fid, 1 - rank, SDIM, &coo_filter);
  make_filter(fid, 1 - rank, NCOMP, &val_filter);
  CHECK(MEDmeshNodeCoordinateAdvancedRd(fid, mesh, MED_NO_DT, MED_NO_IT,
                                        &coo_filter, coo) >= 0, "coordinates read");
  CHECK(MEDfieldValueAdvancedRd(fid, field, MED_NO_DT, MED_NO_IT, MED_NODE, MED_NONE,
                                &val_filter, (unsigned char *)val) >= 0, "field read");
  check_values(coo, val, first, count);
  CHECK(MEDfilterClose(&coo_filter) >= 0, "MEDfilterClose");
  CHECK(MEDfilterClose(&val_filter) >= 0, "MEDfilterClose");
  CHECK(MEDfileClose(fid) >= 0, "MEDfileClose");
  MPI_Barrier(MPI_COMM_WORLD);

  /* Read everything sequentially */
  if (rank == 0) {
    for (i = 0; i < NNODES * SDIM; ++i) coo[i] = -1.0;
    for (i = 0; i < NNODES * NCOMP; ++i) val[i] = 1.0;
    fid = MEDfileOpen(fname, MED_ACC_RDONLY);
    CHECK(fid >= 0, "MEDfileOpen");
    CHECK(MEDmeshNodeCoordinateRd(fid, mesh, MED_NO_DT, MED_NO_IT, MED_FULL_INTERLACE,
                                  coo) >= 0, "sequential coordinates read");
    CHECK(MEDfieldValueRd(fid, field, MED_NO_DT, MED_NO_IT, MED_NODE, MED_NONE,
                          MED_FULL_INTERLACE, MED_ALL_CONSTITUENT,
                          (unsigned char *)val) >= 0, "sequential field read");
    check_values(coo, val, 0, NNODES);
    CHECK(MEDfileClose(fid) >= 0, "MEDfileClose");
  }

  free(coo);
  free(val);
  printf("rank %d of %d: test_par.c PASSED\n", rank, size);
  fflush(stdout);
  MPI_Finalize();
  return 0;
}
